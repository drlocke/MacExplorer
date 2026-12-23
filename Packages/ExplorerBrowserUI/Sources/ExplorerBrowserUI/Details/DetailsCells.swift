import Accessibility
import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// What a Details row shows besides the item (settings and the view state of the row).
struct DetailsRowPresentation: Equatable {
    /// The icon edge (16 or 32 pt, VIEWS-G251; 20/32 pt at large text sizes).
    var iconSize: CGFloat
    /// The item-name font size.
    var fontSize: CGFloat
    /// The secondary font size of the value columns.
    var valueFontSize: CGFloat
    /// Check-box selection (VIEW-191).
    var showsCheckBoxes: Bool
    /// Finder tag dots after the name (VIEW-210).
    var showsTagDots: Bool
    /// Thumbnails in the icon (32-pt icons with Show icon preview, VIEWS-G251).
    var requestsThumbnail: Bool
    /// Hidden items are shown (and ghosted).
    var showsHiddenItems: Bool
    /// Names are underlined (single-click mode, VIEW-092): `always`, or on hover.
    var underline: AppSettings.SingleClickUnderline?
    /// Truncate long names in the middle (`view.truncateInMiddle`).
    var truncatesInMiddle: Bool
}

/// The Name cell of a Details row (VIEW-028, VIEWS-G230): the level's indentation (16 pt per
/// level), the disclosure chevron of folder rows, check box, icon with overlays, display name
/// and tag dots, in this order. Inline rename happens here (``RenameEditorHost``).
@MainActor
final class NameCellView: NSTableCellView, RenameEditorHost, AXCustomContentProvider, AccessibilityLanguageProviding {
    /// The indentation per level of the inline expansion (VIEWS-G230).
    static let indentationPerLevel: CGFloat = 16
    /// The width of the disclosure slot.
    static let disclosureSlotWidth: CGFloat = 16

    /// The icon.
    let iconView = ItemIconView(frame: .zero)
    /// The disclosure chevron (drawn; clicks reach the outline's hit testing).
    let disclosureView = DisclosureChevronView(frame: .zero)
    /// The disclosure state of the row.
    private(set) var disclosure: DetailsDisclosure = .none
    /// The name label.
    let nameLabel = NSTextField(labelWithString: "")
    /// The tag dots.
    let tagDots = TagDotsView(frame: .zero)
    /// The check box (created when check boxes are on).
    private(set) var checkBox: CheckboxOverlay?
    /// The mark of a duplicate that the check box shows instead of the selection (DEV-209).
    private(set) var mark: CheckMark?
    /// The colour of the item's segment in the disk space chart (DEV-206).
    let colorDot = ColorDotView(frame: .zero)
    /// The edge of the colour dot.
    static let colorDotSide: CGFloat = 9

    /// A check box that means something else than the selection.
    struct CheckMark: Equatable {
        /// Whether it is on.
        var check: MenuItemState.Check
        /// Whether it can be changed now.
        var canToggle: Bool
        /// What it does, for VoiceOver.
        var label: String
        /// Why it cannot be changed.
        var toolTip: String?
    }
    /// The item shown.
    private(set) var item: FileItem?
    /// The presentation.
    private(set) var presentation: DetailsRowPresentation?
    /// Toggles the item's check box (VIEW-191).
    var onCheckBoxToggle: (@MainActor (ItemID) -> Void)?
    /// The style state of the row.
    private var visualState = ItemVisualState()
    private var styleEnvironment = ItemStyle.Environment()
    private(set) weak var renameField: FileNameTextField?
    /// The indentation before the content (disclosure levels, VIEWS-G230).
    var indentation: CGFloat = 0 {
        didSet { if indentation != oldValue { needsLayout = true } }
    }
    /// Whether the check box is visible now (hover, selection, VIEW-191).
    var checkBoxVisible = false {
        didSet { if checkBoxVisible != oldValue { needsLayout = true } }
    }
    /// The pointer is over the row (underline on hover).
    var isHovered = false {
        didSet { if isHovered != oldValue { applyName() } }
    }
    /// The matched ranges of the search terms in the name (SRCH-024).
    private(set) var highlightRanges: [NSRange] = []
    /// The custom content of the item (A11Y-G003).
    var accessibilityCustomContent: [AXCustomContent]! = []
    /// Builds the item's accessibility actions and the command source they perform through.
    var accessibilityActionsProvider: (@MainActor () -> (actions: [NSAccessibilityCustomAction], source: AnyObject)?)?
    /// The command source of the last built actions (the actions reference it weakly).
    private var actionSource: AnyObject?
    /// The language of the label and the drawn name (A11Y-G019): the UI language for localized
    /// system names ("Schreibtisch"), `nil` for file names.
    var accessibilityLanguageCode: String? {
        didSet { if accessibilityLanguageCode != oldValue { applyName() } }
    }

    /// `NSAccessibilityLanguageAttribute` has no protocol method (A11Y-G019).
    @available(macOS, deprecated: 10.10)
    nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute == AccessibilityLanguage.attribute { return MainActor.assumeIsolated { accessibilityLanguageCode } }
        return super.accessibilityAttributeValue(attribute)
    }

    @available(macOS, deprecated: 10.10)
    nonisolated override func accessibilityAttributeNames() -> [NSAccessibility.Attribute] {
        let names = super.accessibilityAttributeNames()
        guard MainActor.assumeIsolated({ accessibilityLanguageCode }) != nil, !names.contains(AccessibilityLanguage.attribute) else { return names }
        return names + [AccessibilityLanguage.attribute]
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let built = accessibilityActionsProvider?() else { return super.accessibilityCustomActions() }
        actionSource = built.source
        return built.actions
    }

    /// Voice Control clicks the icon (A11Y-G061).
    override func accessibilityActivationPoint() -> NSPoint {
        guard let window else { return super.accessibilityActivationPoint() }
        let icon = iconFrame
        return window.convertPoint(toScreen: convert(NSPoint(x: icon.midX, y: icon.midY), to: nil))
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureSubviews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureSubviews()
    }

    private func configureSubviews() {
        identifier = DetailsViewController.nameCellIdentifier
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.cell?.truncatesLastVisibleLine = true
        nameLabel.allowsExpansionToolTips = true
        nameLabel.isSelectable = false
        nameLabel.setAccessibilityElement(false)
        textField = nameLabel
        tagDots.setAccessibilityElement(false)
        disclosureView.isHidden = true
        addSubview(disclosureView)
        addSubview(colorDot)
        addSubview(iconView)
        addSubview(nameLabel)
        addSubview(tagDots)
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
    }

    nonisolated override var isFlipped: Bool { true }

    // MARK: Content

    /// Shows an item.
    func configure(item: FileItem, displayName: String, presentation: DetailsRowPresentation, iconContent: ItemIconContent, state: ItemVisualState,
                   environment: ItemStyle.Environment, imageProvider: (any ItemImageProviding)?, accessibility: AccessibilityEnvironment,
                   highlights: [NSRange] = [], disclosure: DetailsDisclosure = .none, depth: Int = 0, mark: CheckMark? = nil, dotColor: NSColor? = nil) {
        highlightRanges = highlights
        setDisclosure(disclosure, depth: depth, color: environment.increasesTextContrast ? Theme.primaryText : Theme.secondaryText)
        let changedItem = self.item?.id != item.id || self.item != item
        self.item = item
        self.presentation = presentation
        visualState = state
        styleEnvironment = environment
        iconView.imageProvider = imageProvider
        if iconView.environment !== accessibility { iconView.environment = accessibility }
        iconView.colorsCompressedAndEncrypted = environment.colorsCompressedAndEncrypted
        if changedItem || iconView.content != iconContent { iconView.configure(iconContent) }
        nameLabel.font = NSFont.systemFont(ofSize: presentation.fontSize)
        nameLabel.lineBreakMode = presentation.truncatesInMiddle ? .byTruncatingMiddle : .byTruncatingTail
        nameLabel.stringValue = displayName
        tagDots.isHidden = !presentation.showsTagDots || item.tags.isEmpty
        tagDots.tags = presentation.showsTagDots ? item.tags : []
        tagDots.diameter = Metrics.tagDotDiameter(forFontSize: presentation.fontSize)
        tagDots.differentiatesWithoutColor = accessibility.differentiatesWithoutColor
        self.mark = mark
        if colorDot.color != dotColor {
            colorDot.color = dotColor
            colorDot.isHidden = dotColor == nil
        }
        if presentation.showsCheckBoxes {
            let box = checkBox ?? makeCheckBox()
            box.check = mark?.check ?? (state.isSelected ? .on : .off)
            box.isEnabled = mark?.canToggle ?? true
            box.toolTip = mark?.toolTip
            box.setAccessibilityLabel(mark?.label ?? box.kind.label)
        } else {
            checkBox?.removeFromSuperview()
            checkBox = nil
        }
        applyName()
        needsLayout = true
    }

    /// Updates the selection and hover state without reloading the icon.
    func update(state: ItemVisualState) {
        guard state != visualState else { return }
        visualState = state
        checkBox?.check = mark?.check ?? (state.isSelected ? .on : .off)
        applyName()
    }

    private func makeCheckBox() -> CheckboxOverlay {
        let box = CheckboxOverlay(kind: .item)
        box.onToggle = { [weak self] in
            guard let self, let id = self.item?.id else { return }
            self.onCheckBoxToggle?(id)
        }
        addSubview(box)
        checkBox = box
        return box
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyName() }
    }

    private func applyName() {
        let style = ItemStyle(state: stateWithEmphasis, environment: styleEnvironment, shape: .row)
        nameLabel.textColor = backgroundStyle == .emphasized && visualState.isSelected ? Theme.selectedText : style.nameColor
        let underline: Bool = switch presentation?.underline {
        case .always?: true
        case .onHover?: isHovered
        case nil: false
        }
        if underline || !highlightRanges.isEmpty || accessibilityLanguageCode != nil {
            var attributes: [NSAttributedString.Key: Any] = [
                .font: nameLabel.font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize), .foregroundColor: nameLabel.textColor ?? Theme.primaryText,
            ]
            if underline { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = nameLabel.lineBreakMode
            attributes[.paragraphStyle] = paragraph
            // A localized system name is spoken in the UI language (A11Y-G019).
            nameLabel.attributedStringValue = AccessibilityLanguage.attributed(
                HitHighlighter.attributedString(nameLabel.stringValue, ranges: highlightRanges, attributes: attributes), language: accessibilityLanguageCode)
        } else if nameLabel.attributedStringValue.length > 0,
                  nameLabel.attributedStringValue.attribute(.underlineStyle, at: 0, effectiveRange: nil) != nil
                    || nameLabel.attributedStringValue.attribute(.backgroundColor, at: 0, effectiveRange: nil) != nil
                    || AccessibilityLanguage.language(of: nameLabel.attributedStringValue) != nil
                    || Self.hasHighlight(nameLabel.attributedStringValue) {
            let text = nameLabel.stringValue
            nameLabel.stringValue = text
        }
    }

    /// Whether an attributed name carries a highlight anywhere.
    static func hasHighlight(_ text: NSAttributedString) -> Bool {
        var found = false
        text.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: text.length)) { value, _, stop in
            if value != nil {
                found = true
                stop.pointee = true
            }
        }
        return found
    }

    private var stateWithEmphasis: ItemVisualState {
        var state = visualState
        state.isEmphasized = backgroundStyle == .emphasized
        return state
    }

    /// Shows the row's level and disclosure state (VIEWS-G230): the chevron points right when
    /// collapsed and down when expanded.
    func setDisclosure(_ disclosure: DetailsDisclosure, depth: Int, color: NSColor) {
        let newIndentation = CGFloat(max(0, depth)) * Self.indentationPerLevel
        if indentation != newIndentation { indentation = newIndentation }
        disclosureView.contentTintColor = color
        guard disclosure != self.disclosure else { return }
        self.disclosure = disclosure
        disclosureView.isHidden = !disclosure.showsChevron
        disclosureView.setExpanded(disclosure == .expanded)
        needsLayout = true
    }

    /// The frame of the disclosure chevron's hit area (`nil` for rows without one).
    var disclosureFrame: NSRect? {
        guard disclosure.showsChevron else { return nil }
        let side = Metrics.minimumHitTarget
        let slot = disclosureSlot
        return NSRect(x: slot.midX - side / 2, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
    }

    private var disclosureSlot: NSRect {
        let width = disclosure == .none ? 0 : Self.disclosureSlotWidth
        return NSRect(x: indentation + 2, y: 0, width: width, height: bounds.height)
    }

    /// Where the check box, icon and name start: after the indentation and the disclosure slot.
    private var contentStart: CGFloat {
        disclosure == .none ? indentation + 4 : disclosureSlot.maxX + 2
    }

    /// Where the content of a row of `depth` starts (Size Column to Fit, VIEW-026).
    static func leadingOffset(depth: Int, showsDisclosure: Bool) -> CGFloat {
        let indentation = CGFloat(max(0, depth)) * indentationPerLevel
        return showsDisclosure ? indentation + 2 + disclosureSlotWidth + 2 : indentation + 4
    }

    // MARK: Layout

    /// The icon frame in the cell.
    var iconFrame: NSRect {
        let size = presentation?.iconSize ?? 16
        var x = contentStart
        if !colorDot.isHidden { x += Self.colorDotSide + 6 }
        if checkBox != nil { x += CheckboxOverlay.edge + 4 }
        return NSRect(x: x, y: ((bounds.height - size) / 2).rounded(), width: size, height: size)
    }

    /// The frame of the name text as drawn (the hit area of a file drag and slow-click rename).
    var nameTextFrame: NSRect {
        let label = nameLabel.frame
        let width = min(label.width, ceil(nameLabel.attributedStringValue.size().width) + 4)
        return NSRect(x: label.minX, y: label.minY, width: max(0, width), height: label.height)
    }

    /// Whether the name is truncated (VIEW-173).
    var isNameTruncated: Bool {
        ceil(nameLabel.attributedStringValue.size().width) + 4 > nameLabel.frame.width
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        if disclosure.showsChevron {
            let slot = disclosureSlot
            let side: CGFloat = 12
            disclosureView.frame = NSRect(x: (slot.midX - side / 2).rounded(), y: ((height - side) / 2).rounded(), width: side, height: side)
        }
        var x = contentStart
        if !colorDot.isHidden {
            let side = Self.colorDotSide
            colorDot.frame = NSRect(x: x, y: ((height - side) / 2).rounded(), width: side, height: side)
            x += side + 6
        }
        if let checkBox {
            let edge = CheckboxOverlay.edge
            checkBox.frame = Metrics.hitRect(for: NSRect(x: x, y: ((height - edge) / 2).rounded(), width: edge, height: edge))
            checkBox.isHidden = !checkBoxVisible && !(checkBox.check == .on)
            x += edge + 4
        }
        let iconSize = presentation?.iconSize ?? 16
        iconView.frame = NSRect(x: x, y: ((height - iconSize) / 2).rounded(), width: iconSize, height: iconSize)
        x += iconSize + 6
        let dotsWidth = tagDots.isHidden ? 0 : tagDots.intrinsicContentSize.width + 6
        let labelHeight = ceil(nameLabel.intrinsicContentSize.height)
        let available = max(0, bounds.width - x - dotsWidth - 4)
        let textWidth = min(available, ceil(nameLabel.intrinsicContentSize.width))
        nameLabel.frame = NSRect(x: x, y: ((height - labelHeight) / 2).rounded(), width: available, height: labelHeight)
        if !tagDots.isHidden {
            let size = tagDots.intrinsicContentSize
            tagDots.frame = NSRect(x: x + textWidth + 4, y: ((height - size.height) / 2).rounded(), width: size.width, height: size.height)
        }
        if let renameField {
            renameField.frame = renameFrame
        }
    }

    private var renameFrame: NSRect {
        let label = nameLabel.frame
        let height = max(label.height + 4, ceil(renameField?.intrinsicContentSize.height ?? label.height))
        return NSRect(x: label.minX - 3, y: ((bounds.height - height) / 2).rounded(), width: max(60, bounds.width - label.minX), height: height)
    }

    // MARK: RenameEditorHost

    func showRenameEditor(_ field: FileNameTextField) {
        renameField = field
        field.font = nameLabel.font
        nameLabel.isHidden = true
        tagDots.isHidden = true
        addSubview(field)
        field.frame = renameFrame
    }

    func hideRenameEditor(_ field: FileNameTextField) {
        field.removeFromSuperview()
        if renameField === field { renameField = nil }
        nameLabel.isHidden = false
        tagDots.isHidden = !(presentation?.showsTagDots ?? false) || (item?.tags.isEmpty ?? true)
        needsLayout = true
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        if let renameField { hideRenameEditor(renameField) }
        iconView.clear()
        item = nil
        isHovered = false
        checkBoxVisible = false
    }
}

/// The disclosure chevron of a folder row (VIEWS-G230): `chevron.right` when collapsed,
/// `chevron.down` when expanded. It takes no clicks itself: the outline's hit testing reports
/// the chevron, so a click toggles the row without changing the selection.
@MainActor
final class DisclosureChevronView: NSImageView {
    /// Whether the chevron points down.
    private(set) var isExpanded = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        imageScaling = .scaleProportionallyDown
        image = Self.image(expanded: false)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private static func image(expanded: Bool) -> NSImage {
        SymbolCatalog.image(expanded ? SymbolCatalog.Glyph.chevronDown.name : SymbolCatalog.Glyph.chevronRight.name, pointSize: 10, weight: .semibold)
    }

    /// Shows the expanded or collapsed chevron.
    func setExpanded(_ expanded: Bool) {
        guard expanded != isExpanded || image == nil else { return }
        isExpanded = expanded
        image = Self.image(expanded: expanded)
    }
}

/// The placeholder row of an expanded folder (VIEWS-G233): "Loading…" with a small spinner
/// after 150 ms, or one inline error ("You don't have permission to see its contents."). It is
/// indented like the folder's children and is not selectable.
@MainActor
final class PlaceholderCellView: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("details.placeholderCell")
    /// The text.
    let label = NSTextField(labelWithString: "")
    /// The spinner of the loading row.
    let spinner = NSProgressIndicator()
    private(set) var placeholder: DetailsPlaceholder?
    private var indentation: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = Self.identifier
        label.lineBreakMode = .byTruncatingTail
        label.setAccessibilityElement(false)
        textField = label
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isIndeterminate = true
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        addSubview(spinner)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows a placeholder at a level.
    func configure(_ placeholder: DetailsPlaceholder, depth: Int, fontSize: CGFloat, color: NSColor) {
        self.placeholder = placeholder
        indentation = CGFloat(max(0, depth)) * NameCellView.indentationPerLevel + NameCellView.disclosureSlotWidth + 4
        label.font = NSFont.systemFont(ofSize: fontSize)
        label.textColor = color
        switch placeholder {
        case .loading:
            label.stringValue = loc("details.inline.loading")
            spinner.isHidden = false
            spinner.startAnimation(nil)
        case .message(let text):
            label.stringValue = text
            spinner.stopAnimation(nil)
            spinner.isHidden = true
        }
        setAccessibilityLabel(label.stringValue)
        setAccessibilityValue(label.stringValue)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        var x = indentation + 4
        if !spinner.isHidden {
            let side: CGFloat = 12
            spinner.frame = NSRect(x: x, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
            x += side + 6
        }
        let height = ceil(label.intrinsicContentSize.height)
        label.frame = NSRect(x: x, y: ((bounds.height - height) / 2).rounded(), width: max(0, bounds.width - x - 4), height: height)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        spinner.stopAnimation(nil)
        placeholder = nil
    }
}

extension CheckboxOverlay {
    /// The drawn edge of an item check box.
    static let edge: CGFloat = 14
}

/// A value cell of a Details column (VIEW-027, A11Y-G004): the formatted value, aligned per the
/// property; VoiceOver reads the spoken form (sizes in words, full dates).
@MainActor
final class ValueCellView: NSTableCellView {
    /// A progress bar before the value (another app's progress in the Status column, MAC-G051).
    struct Bar: Equatable {
        /// 0…1; `nil` is indeterminate.
        var fraction: Double?
        /// The indeterminate segment stands still.
        var reducesMotion = false
        /// The fill colour; `nil` is the accent colour.
        var color: NSColor?
        /// The width of the bar.
        var width = ValueCellView.barWidth
    }

    /// The value label.
    let label = NSTextField(labelWithString: "")
    private var visualState = ItemVisualState()
    private var styleEnvironment = ItemStyle.Environment()
    /// The progress bar, when shown.
    private(set) var progressBar: ItemProgressBarView?
    /// The width of the progress bar.
    nonisolated static let barWidth: CGFloat = 40
    private var shownBarWidth = ValueCellView.barWidth

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        label.lineBreakMode = .byTruncatingTail
        label.allowsExpansionToolTips = true
        label.setAccessibilityElement(false)
        textField = label
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.cell)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows a value.
    func configure(text: String, spoken: String?, alignment: NSTextAlignment, fontSize: CGFloat, toolTip: String?, state: ItemVisualState,
                   environment: ItemStyle.Environment, bar: Bar? = nil) {
        if let bar {
            let view = progressBar ?? ItemProgressBarView(frame: .zero)
            if progressBar == nil {
                addSubview(view)
                progressBar = view
            }
            view.fraction = bar.fraction
            view.reducesMotion = bar.reducesMotion
            view.fillColor = bar.color
            shownBarWidth = bar.width
        } else if let progressBar {
            progressBar.removeFromSuperview()
            self.progressBar = nil
        }
        label.stringValue = text
        label.alignment = alignment
        label.font = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
        label.toolTip = toolTip
        visualState = state
        styleEnvironment = environment
        setAccessibilityLabel(spoken ?? text)
        applyColor()
        needsLayout = true
    }

    /// Updates the selection state.
    func update(state: ItemVisualState) {
        guard state != visualState else { return }
        visualState = state
        applyColor()
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { applyColor() }
    }

    private func applyColor() {
        var state = visualState
        state.isEmphasized = backgroundStyle == .emphasized
        let style = ItemStyle(state: state, environment: styleEnvironment, shape: .row)
        label.textColor = backgroundStyle == .emphasized && visualState.isSelected ? Theme.selectedText : style.secondaryTextColor
    }

    override func layout() {
        super.layout()
        let height = ceil(label.intrinsicContentSize.height)
        var leading: CGFloat = 4
        if let progressBar {
            let width = min(shownBarWidth, max(0, bounds.width - 8))
            progressBar.frame = NSRect(x: leading, y: ((bounds.height - 4) / 2).rounded(), width: width, height: 4)
            leading += width + 6
        }
        label.frame = NSRect(x: leading, y: ((bounds.height - height) / 2).rounded(), width: max(0, bounds.width - leading - 4), height: height)
    }
}

/// The header row of a group (VIEW-051, VIEW-052, A11Y-G006): chevron, "Label (count)" and a
/// line to the trailing edge. VoiceOver reads it as a level-2 heading with its count and
/// expanded state; the chevron is not a separate element.
@MainActor
final class GroupHeaderView: NSTableCellView {
    /// The chevron button.
    let chevron = NSButton()
    /// The title label.
    let titleLabel = NSTextField(labelWithString: "")
    private let line = NSBox()
    /// The group shown.
    private(set) var group: ContentsGroup?
    /// Whether the group is collapsed.
    private(set) var isCollapsed = false
    /// The header has keyboard focus.
    var hasKeyboardFocus = false {
        didSet { if hasKeyboardFocus != oldValue { needsDisplay = true } }
    }
    /// Toggles the group (⌥: all groups).
    var onToggle: (@MainActor (String, Bool) -> Void)?
    /// Selects the group's items.
    var onSelectAll: (@MainActor (String) -> Void)?
    /// The accessibility actions.
    var accessibilityActionsProvider: (@MainActor (String) -> [NSAccessibilityCustomAction])?
    private var reducesMotion = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = DetailsViewController.groupCellIdentifier
        chevron.isBordered = false
        chevron.bezelStyle = .regularSquare
        chevron.imagePosition = .imageOnly
        chevron.setButtonType(.momentaryChange)
        chevron.target = self
        chevron.action = #selector(toggle(_:))
        chevron.setAccessibilityElement(false)
        chevron.refusesFirstResponder = true
        titleLabel.setAccessibilityElement(false)
        titleLabel.lineBreakMode = .byTruncatingTail
        line.boxType = .separator
        line.setAccessibilityElement(false)
        addSubview(chevron)
        addSubview(titleLabel)
        addSubview(line)
        setAccessibilityElement(true)
        setAccessibilityRole(Self.headingRole)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows a group.
    func configure(group: ContentsGroup, isCollapsed: Bool, typography: Typography, secondaryColor: NSColor, reducesMotion: Bool) {
        let changedState = self.isCollapsed != isCollapsed && self.group?.id == group.id
        self.group = group
        self.isCollapsed = isCollapsed
        self.reducesMotion = reducesMotion
        titleLabel.stringValue = group.title
        titleLabel.font = typography.font(.headline)
        titleLabel.textColor = secondaryColor
        chevron.image = SymbolCatalog.image(SymbolCatalog.Glyph.chevronRight.name, pointSize: 10, weight: .semibold)
        chevron.contentTintColor = secondaryColor
        // The chevron points right when collapsed and turns down when expanded; the turn is
        // animated unless motion is reduced (VIEW-052). The header is flipped, so a positive
        // angle turns the glyph clockwise.
        let rotation: CGFloat = isCollapsed ? 0 : 90
        if changedState, !reducesMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.duration(for: Motion.groupCollapse, level: .full)
                chevron.animator().frameCenterRotation = rotation
            }
        } else {
            chevron.frameCenterRotation = rotation
        }
        setAccessibilityLabel(group.label)
        setAccessibilityValue(isCollapsed ? loc("group.accessibility.collapsed \(group.count)") : loc("group.accessibility.expanded \(group.count)"))
        setAccessibilityExpanded(!isCollapsed)
        setAccessibilityCustomActions(accessibilityActionsProvider?(group.id) ?? [])
        needsLayout = true
    }

    /// The heading level (A11Y-G006: group headers are level 2). AppKit has no protocol method
    /// for `NSAccessibilityHeadingLevelAttribute`, so the attribute is answered here.
    @available(macOS, deprecated: 10.10)
    nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute.rawValue == Self.headingLevelAttribute { return Self.headingLevel }
        return super.accessibilityAttributeValue(attribute)
    }

    /// The heading level VoiceOver receives (`NSAccessibilityHeadingLevelAttribute`).
    var accessibilityHeadingLevel: Int { Self.headingLevel }

    /// `NSAccessibilityHeadingRole` (macOS 26).
    static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")
    /// `NSAccessibilityHeadingLevelAttribute`.
    nonisolated static let headingLevelAttribute = "AXHeadingLevel"
    /// The heading level of group headers.
    nonisolated static let headingLevel = 2

    override func accessibilityPerformPress() -> Bool {
        guard let group else { return false }
        onToggle?(group.id, false)
        return true
    }

    @objc private func toggle(_ sender: NSButton) {
        guard let group else { return }
        let allGroups = NSApp.currentEvent?.modifierFlags.contains(.option) ?? false
        onToggle?(group.id, allGroups)
    }

    /// The chevron's frame (hit testing of the outline view).
    var chevronFrame: NSRect {
        let side = Metrics.minimumHitTarget
        return NSRect(x: 2, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
    }

    /// The label's frame.
    var labelFrame: NSRect { titleLabel.frame }

    override func layout() {
        super.layout()
        let height = bounds.height
        let chevronSide: CGFloat = Metrics.minimumHitTarget
        let chevronSlot = NSRect(x: 2, y: ((height - chevronSide) / 2).rounded(), width: chevronSide, height: chevronSide)
        let rotation = chevron.frameCenterRotation
        chevron.frameCenterRotation = 0
        chevron.frame = chevronSlot
        chevron.frameCenterRotation = rotation
        let labelHeight = ceil(titleLabel.intrinsicContentSize.height)
        // A few points of slack: a label exactly as wide as its intrinsic size can still
        // truncate its last glyph when it is drawn into a layer or a cached bitmap. The label
        // follows the chevron's slot, not its rotated frame.
        let labelWidth = min(ceil(titleLabel.intrinsicContentSize.width) + 4, max(0, bounds.width - chevronSlot.maxX - 16))
        titleLabel.frame = NSRect(x: chevronSlot.maxX + 2, y: ((height - labelHeight) / 2).rounded(), width: labelWidth, height: labelHeight)
        let lineX = titleLabel.frame.maxX + 8
        line.frame = NSRect(x: lineX, y: (height / 2).rounded(), width: max(0, bounds.width - lineX - 8), height: 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard hasKeyboardFocus else { return }
        NSColor.keyboardFocusIndicatorColor.setStroke()
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 4, yRadius: 4)
        path.lineWidth = 2
        path.stroke()
    }
}

/// The row view of item rows (VIEW-142 … VIEW-145): selection in the accent colour while the
/// table is first responder (gray otherwise), the subtle hover fill, the drop-target highlight,
/// the dashed keyboard focus ring (VIEW-144) and the Increase Contrast borders.
@MainActor
final class DetailsRowView: NSTableRowView {
    /// The pointer is over the row (VIEW-143).
    var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }
    /// The row is the drop target (VIEW-145).
    var isDropTarget = false {
        didSet { if isDropTarget != oldValue { needsDisplay = true } }
    }
    /// Where the row lies in a highlighted folder block (VIEWS-G236): one outline goes around
    /// the folder row and the rows of its children.
    enum DropBlockPosition: Hashable {
        case single, first, middle, last
    }
    /// The row's position in the drop-target block.
    var dropBlockPosition: DropBlockPosition = .single {
        didSet { if dropBlockPosition != oldValue { needsDisplay = true } }
    }
    /// The row is the focused item and the ring is shown (VIEW-144).
    var showsFocusRing = false {
        didSet { if showsFocusRing != oldValue { needsDisplay = true } }
    }
    /// The style environment.
    var styleEnvironment = ItemStyle.Environment() {
        didSet { if styleEnvironment != oldValue { needsDisplay = true } }
    }
    /// The level of the row in the inline expansion (VIEWS-G230), reported to VoiceOver.
    var disclosureLevel = 0
    /// The disclosure state, reported to VoiceOver (AXDisclosing).
    var disclosure: DetailsDisclosure = .none
    /// Expands (`true`) or collapses the row's folder when VoiceOver toggles the disclosure.
    var onSetDisclosed: (@MainActor (Bool) -> Void)?
    /// The row view of the folder the row belongs to (AXDisclosedByRow).
    var disclosedByRowProvider: (@MainActor () -> Any?)?
    /// The row views of the folder's visible children (AXDisclosedRows).
    var disclosedRowsProvider: (@MainActor () -> [Any])?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = DetailsViewController.rowViewIdentifier
    }

    // MARK: Accessibility (VIEWS-G230: level and expanded state)

    override func accessibilityDisclosureLevel() -> Int { disclosureLevel }

    override func isAccessibilityDisclosed() -> Bool { disclosure == .expanded }

    override func setAccessibilityDisclosed(_ accessibilityDisclosed: Bool) {
        guard disclosure.showsChevron else { return }
        onSetDisclosed?(accessibilityDisclosed)
    }

    override func isAccessibilityExpanded() -> Bool { disclosure == .expanded }

    override func accessibilityDisclosedByRow() -> Any? {
        disclosedByRowProvider?() ?? super.accessibilityDisclosedByRow()
    }

    override func accessibilityDisclosedRows() -> Any? {
        guard disclosure == .expanded, let rows = disclosedRowsProvider?() else { return super.accessibilityDisclosedRows() }
        return rows
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    private var style: ItemStyle {
        ItemStyle(state: ItemVisualState(isSelected: isSelected, isEmphasized: isEmphasized, isHovered: isHovered, isDropTarget: isDropTarget),
                  environment: styleEnvironment, shape: .row)
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        let style = style
        if !isSelected, let hover = style.hoverFill {
            hover.setFill()
            bounds.fill()
            if style.hoverBorderWidth > 0 {
                Theme.hoverBorder.setStroke()
                let path = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
                path.lineWidth = style.hoverBorderWidth
                path.stroke()
            }
        }
        if isDropTarget {
            if let fill = style.dropTargetFill {
                fill.setFill()
                bounds.fill()
            }
            Theme.dropTargetBorder.setStroke()
            dropOutline().stroke()
        }
    }

    /// The drop-target outline of the row: a rounded rectangle for a single row, the open edges
    /// of the block's first, middle and last rows otherwise.
    func dropOutline() -> NSBezierPath {
        let rect = bounds.insetBy(dx: 1, dy: 0)
        let path: NSBezierPath
        switch dropBlockPosition {
        case .single:
            path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 3, yRadius: 3)
        case .first:
            // Flipped: minY is the top edge.
            path = NSBezierPath()
            path.move(to: NSPoint(x: rect.minX, y: rect.maxY))
            path.line(to: NSPoint(x: rect.minX, y: rect.minY + 1))
            path.line(to: NSPoint(x: rect.maxX, y: rect.minY + 1))
            path.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        case .middle:
            path = NSBezierPath()
            path.move(to: NSPoint(x: rect.minX, y: rect.minY))
            path.line(to: NSPoint(x: rect.minX, y: rect.maxY))
            path.move(to: NSPoint(x: rect.maxX, y: rect.minY))
            path.line(to: NSPoint(x: rect.maxX, y: rect.maxY))
        case .last:
            path = NSBezierPath()
            path.move(to: NSPoint(x: rect.minX, y: rect.minY))
            path.line(to: NSPoint(x: rect.minX, y: rect.maxY - 1))
            path.line(to: NSPoint(x: rect.maxX, y: rect.maxY - 1))
            path.line(to: NSPoint(x: rect.maxX, y: rect.minY))
        }
        path.lineWidth = 2
        return path
    }

    override func drawSelection(in dirtyRect: NSRect) {
        let style = style
        guard let fill = style.selectionFill else { return }
        fill.setFill()
        bounds.fill()
        if style.selectionBorderWidth > 0 {
            Theme.selectionBorder.setStroke()
            let path = NSBezierPath(rect: bounds.insetBy(dx: 0.5, dy: 0.5))
            path.lineWidth = style.selectionBorderWidth
            path.stroke()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard showsFocusRing else { return }
        NSColor.keyboardFocusIndicatorColor.setStroke()
        let path = NSBezierPath(rect: bounds.insetBy(dx: 1, dy: 1))
        path.lineWidth = 2
        path.setLineDash([3, 2], count: 2, phase: 0)
        path.stroke()
        if styleEnvironment.increasesContrast { FocusRingSupport.drawContrastOutline(NSBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))) }
    }

    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        isSelected && isEmphasized ? .emphasized : .normal
    }
}

/// The row view of group header rows: no selection, no floating (VIEW-057).
@MainActor
final class GroupRowView: NSTableRowView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = DetailsViewController.groupRowViewIdentifier
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override func drawSelection(in dirtyRect: NSRect) {}

    override func drawBackground(in dirtyRect: NSRect) {}
}
