import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

// MARK: - Section

/// One section of the Home page (A11Y-G010): an accessibility group labelled by the section
/// title whose children are the heading, the entries' container and the empty-section hint.
@MainActor
final class HomeSectionView: NSView {
    /// The section identity.
    let sectionID: String
    /// The heading.
    let header = HomeSectionHeaderView(frame: .zero)
    /// The entries' container (an `AXList` of tiles or an `AXTable` of rows).
    let itemsView: HomeItemsView
    /// The list's column header.
    private(set) var listHeader: HomeListHeaderView?
    /// The hint of an empty section.
    let hintLabel = NSTextField(labelWithString: "")

    init(sectionID: String, style: HomeSectionStyle) {
        self.sectionID = sectionID
        itemsView = HomeItemsView(style: style)
        super.init(frame: .zero)
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.setAccessibilityRole(.staticText)
        addSubview(header)
        addSubview(itemsView)
        addSubview(hintLabel)
        if style == .list {
            let listHeader = HomeListHeaderView(frame: .zero)
            addSubview(listHeader)
            self.listHeader = listHeader
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func accessibilityChildren() -> [Any]? {
        var children: [Any] = [header]
        if let listHeader, !listHeader.isHidden { children.append(listHeader) }
        if !itemsView.isHidden { children.append(itemsView) }
        if !hintLabel.isHidden { children.append(hintLabel) }
        return children
    }
}

// MARK: - Section header

/// The header of a Home section (PANE-040, A11Y-G010): a chevron and the title, a level-1
/// heading whose value is "<N> items, expanded/collapsed"; press toggles the section, and the
/// focus ring shows keyboard focus.
@MainActor
final class HomeSectionHeaderView: NSView {
    private let chevron = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    /// Whether the section is collapsed.
    private(set) var isCollapsed = false
    /// The header has keyboard focus.
    var hasKeyboardFocus = false {
        didSet { if hasKeyboardFocus != oldValue { needsDisplay = true } }
    }
    /// The pointer is over the header.
    /// Increase Contrast: the focused header gets the 2-pt `labelColor` outline (A11Y-G048).
    var increasesContrast = false {
        didSet { if increasesContrast != oldValue { needsDisplay = true } }
    }
    var isHovered = false {
        didSet { if isHovered != oldValue { needsDisplay = true } }
    }
    /// Toggles the section (press, VoiceOver).
    var onToggle: (@MainActor () -> Void)?
    private var reducesMotion = false
    private var customActions: [NSAccessibilityCustomAction] = []

    /// The heading level of Home section titles (A11Y-G010).
    nonisolated static let headingLevel = 1

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        chevron.imageScaling = .scaleProportionallyDown
        chevron.setAccessibilityElement(false)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setAccessibilityElement(false)
        addSubview(chevron)
        addSubview(titleLabel)
        setAccessibilityElement(true)
        setAccessibilityRole(GroupHeaderView.headingRole)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows a section's title and state.
    func configure(title: String, count: Int, isCollapsed: Bool, typography: Typography, reducesMotion: Bool, actions: [NSAccessibilityCustomAction]) {
        let changed = self.isCollapsed != isCollapsed && !titleLabel.stringValue.isEmpty
        self.isCollapsed = isCollapsed
        self.reducesMotion = reducesMotion
        titleLabel.stringValue = title
        titleLabel.font = NSFont.systemFont(ofSize: (typography.pointSize(.body) * 1.1).rounded(), weight: .semibold)
        titleLabel.textColor = Theme.primaryText
        chevron.image = SymbolCatalog.image(SymbolCatalog.Glyph.chevronRight.name, pointSize: 11, weight: .semibold)
        chevron.contentTintColor = NSColor.secondaryLabelColor
        chevron.wantsLayer = true
        // The header is flipped: +90° turns the right-pointing chevron down (expanded).
        let rotation: CGFloat = isCollapsed ? 0 : 90
        if changed, !reducesMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.duration(for: Motion.groupCollapse, level: .full)
                chevron.animator().frameCenterRotation = rotation
            }
        } else {
            chevron.frameCenterRotation = rotation
        }
        customActions = actions
        setAccessibilityLabel(title)
        setAccessibilityValue(isCollapsed ? loc("home.section.accessibility.collapsed \(count)") : loc("home.section.accessibility.expanded \(count)"))
        setAccessibilityExpanded(!isCollapsed)
        setAccessibilityHelp(isCollapsed ? AccessibleControlLabel.expandSection(title).label : AccessibleControlLabel.collapseSection(title).label)
        needsLayout = true
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { customActions }

    @available(macOS, deprecated: 10.10)
    nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute.rawValue == GroupHeaderView.headingLevelAttribute { return Self.headingLevel }
        return super.accessibilityAttributeValue(attribute)
    }

    /// The heading level (tests).
    var accessibilityHeadingLevel: Int { Self.headingLevel }

    override func accessibilityPerformPress() -> Bool {
        onToggle?()
        return true
    }

    /// The chevron's hit area.
    var chevronFrame: NSRect {
        NSRect(x: 0, y: ((bounds.height - Metrics.minimumHitTarget) / 2).rounded(), width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget)
    }

    /// The title's frame.
    var titleFrame: NSRect { titleLabel.frame }

    override func layout() {
        super.layout()
        let rotation = chevron.frameCenterRotation
        chevron.frameCenterRotation = 0
        chevron.frame = chevronFrame.insetBy(dx: 3, dy: 3)
        chevron.frameCenterRotation = rotation
        let height = ceil(titleLabel.intrinsicContentSize.height)
        let width = min(ceil(titleLabel.intrinsicContentSize.width) + 4, max(0, bounds.width - chevronFrame.maxX - 8))
        titleLabel.frame = NSRect(x: chevronFrame.maxX + 4, y: ((bounds.height - height) / 2).rounded(), width: width, height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            Theme.hoverFill.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: 2, width: titleLabel.frame.maxX + 8, height: bounds.height - 4), xRadius: 5, yRadius: 5).fill()
        }
        // The ring is the system focus ring the page draws around ``focusRingRect`` (A11Y-G048);
        // Increase Contrast adds the outline.
        guard hasKeyboardFocus, increasesContrast else { return }
        FocusRingSupport.drawContrastOutline(FocusRingSupport.pillMask(focusRingRect, cornerRadius: Self.focusRingCornerRadius))
    }

    /// The focus ring's shape: the pill around the chevron and the title.
    var focusRingRect: NSRect { NSRect(x: 1, y: 2, width: titleLabel.frame.maxX + 6, height: bounds.height - 4) }

    /// The corner radius of the focus ring.
    static let focusRingCornerRadius: CGFloat = 5

    /// Whether the header shows the focus ring (tests).
    var drawsFocusRing: Bool { hasKeyboardFocus }
}

// MARK: - Items container

/// The container of a section's entries: an `AXList` (`AXCollectionList`) of tiles or chips, or
/// an `AXTable` of list rows with the column headers (A11Y-G010).
@MainActor
final class HomeItemsView: NSView {
    /// The style.
    let style: HomeSectionStyle
    /// The entry views in display order.
    var entryViews: [NSView] = []
    /// The column header of a list.
    weak var columnHeader: HomeListHeaderView?
    /// The selected entry views (VoiceOver).
    var selectedEntryViews: () -> [NSView] = { [] }

    init(style: HomeSectionStyle) {
        self.style = style
        super.init(frame: .zero)
        setAccessibilityElement(true)
        switch style {
        case .tiles, .chips:
            setAccessibilityRole(.list)
            setAccessibilitySubrole(GridAccessibilityNames.collectionList)
        case .list:
            setAccessibilityRole(.table)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func accessibilityChildren() -> [Any]? { entryViews }

    override func accessibilityRows() -> [Any]? { style == .list ? entryViews : nil }

    override func accessibilitySelectedChildren() -> [Any]? { selectedEntryViews() }

    override func accessibilitySelectedRows() -> [Any]? { style == .list ? selectedEntryViews() : nil }

    override func accessibilityColumns() -> [Any]? { style == .list ? columnHeader?.columnElements : nil }

    override func accessibilityColumnHeaderUIElements() -> [Any]? { style == .list ? columnHeader?.columnElements : nil }

    override func accessibilityRowCount() -> Int { style == .list ? entryViews.count : 0 }

    override func accessibilityColumnCount() -> Int { style == .list ? (columnHeader?.columns.count ?? 0) : 0 }
}

// MARK: - Tile

/// A Quick access tile or Recommended card (PANE-041, PANE-048): the Tiles item view (48-pt
/// icon, name, subtitle, selection and hover drawing, inline rename) with the pin glyph of a
/// pinned folder or the clock of a frequent one. Not a mouse target itself: the page routes
/// every click (the Windows click model).
@MainActor
final class HomeTileView: NSView, AccessibilityLanguageProviding {
    /// The item view.
    let itemView = GridItemView(frame: .zero)
    /// The language of the tile's label (A11Y-G019): the UI language for localized system names
    /// ("Schreibtisch"), `nil` for file names.
    var accessibilityLanguageCode: String?
    private let glyph = NSImageView()
    /// The entry shown.
    private(set) var entry: HomeEntry?
    /// Builds the tile's custom actions when VoiceOver asks (A11Y-G010).
    var actionsProvider: (@MainActor () -> [NSAccessibilityCustomAction])?
    /// Opens the tile (AXPress).
    var onPress: (@MainActor () -> Bool)?
    /// Opens the tile's context menu (AXShowMenu).
    var onShowMenu: (@MainActor () -> Bool)?
    /// Selects or deselects the tile (VoiceOver).
    var onSelect: (@MainActor (Bool) -> Void)?
    /// Whether the tile is selected.
    var isSelectedForAccessibility = false
    /// The symbol of the tile's glyph: the pin of a pinned folder, the clock of a frequent one.
    private(set) var glyphSymbol: String?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        glyph.imageScaling = .scaleProportionallyDown
        glyph.setAccessibilityElement(false)
        addSubview(itemView)
        addSubview(glyph)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The rename editor takes its own clicks; everything else goes to the page.
        itemView.renameField.flatMap { $0.hitTest(convert(point, to: $0.superview)) }
    }

    /// Shows an entry.
    func configure(entry: HomeEntry, configuration: GridItemConfiguration, imageProvider: (any ItemImageProviding)?, accessibility: AccessibilityEnvironment) {
        self.entry = entry
        // The page draws the system focus ring around the tile (A11Y-G048).
        itemView.usesSystemFocusRing = true
        itemView.configure(configuration, imageProvider: imageProvider, accessibility: accessibility)
        let symbol: String? = switch entry.role {
        case .pinned: SymbolCatalog.Glyph.pin.name
        case .frequent: "clock"
        default: nil
        }
        glyphSymbol = symbol
        glyph.image = symbol.map { SymbolCatalog.image($0, pointSize: 10, weight: .regular) }
        glyph.contentTintColor = configuration.state.isSelected && configuration.state.isEmphasized ? Theme.selectedText : NSColor.tertiaryLabelColor
        glyph.isHidden = symbol == nil
        alphaValue = entry.isAvailable ? 1 : 0.5
        needsLayout = true
    }

    /// Updates the selection and hover state.
    func update(state: ItemVisualState, showsFocusRing: Bool) {
        itemView.update(state: state, showsFocusRing: showsFocusRing, checkBoxVisible: false)
        glyph.contentTintColor = state.isSelected && state.isEmphasized ? Theme.selectedText : NSColor.tertiaryLabelColor
        isSelectedForAccessibility = state.isSelected
    }

    override func layout() {
        super.layout()
        itemView.frame = bounds
        // The pin or clock sits at the trailing edge, centred on the tile.
        let side: CGFloat = 12
        glyph.frame = NSRect(x: bounds.maxX - side - 10, y: ((bounds.height - side) / 2).rounded(), width: side, height: side)
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { actionsProvider?() }

    override func accessibilityPerformPress() -> Bool { onPress?() ?? false }

    override func accessibilityPerformShowMenu() -> Bool { onShowMenu?() ?? false }

    /// Voice Control clicks the tile's icon (A11Y-G061).
    override func accessibilityActivationPoint() -> NSPoint {
        guard let window else { return super.accessibilityActivationPoint() }
        let icon = itemView.convert(itemView.iconFrame, to: nil)
        return window.convertPoint(toScreen: NSPoint(x: icon.midX, y: icon.midY))
    }

    override func isAccessibilitySelected() -> Bool { isSelectedForAccessibility }

    override func setAccessibilitySelected(_ accessibilitySelected: Bool) { onSelect?(accessibilitySelected) }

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
}

// MARK: - Chip

/// A tag chip of the Tags section (MAC-G025): the tag's colour dot, its name and the number of
/// tagged items in a capsule; a click opens the tag's view, a drop tags the dragged files.
@MainActor
final class HomeChipView: NSView {
    /// The entry shown.
    private(set) var entry: HomeEntry?
    private var state = ItemVisualState()
    private var styleEnvironment = ItemStyle.Environment()
    /// Whether the chip shows the keyboard focus ring (the page draws the system ring, A11Y-G048).
    private(set) var showsFocusRing = false
    private var font = Typography().font(.body)
    private var countFont = Typography().font(.secondary)
    private var differentiatesWithoutColor = false
    /// Opens the chip (AXPress).
    var onPress: (@MainActor () -> Bool)?
    /// Opens the chip's context menu (AXShowMenu).
    var onShowMenu: (@MainActor () -> Bool)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The width a chip needs for a name and count.
    static func width(name: String, count: Int?, font: NSFont, countFont: NSFont) -> CGFloat {
        let nameWidth = NameLabelLayout.measure(name, font: font as CTFont)
        let countWidth = count.map { NameLabelLayout.measure(String($0), font: countFont as CTFont) + 6 } ?? 0
        return (10 + 10 + 6 + nameWidth + countWidth + 12).rounded(.up)
    }

    /// Shows an entry.
    func configure(entry: HomeEntry, state: ItemVisualState, environment: ItemStyle.Environment, showsFocusRing: Bool, typography: Typography,
                   differentiatesWithoutColor: Bool) {
        self.entry = entry
        self.state = state
        styleEnvironment = environment
        self.showsFocusRing = showsFocusRing
        font = typography.font(.body)
        countFont = typography.font(.secondary)
        self.differentiatesWithoutColor = differentiatesWithoutColor
        let name = entry.item.displayName
        setAccessibilityLabel(entry.itemCount.map { loc("home.tag.accessibility \(name) \($0)") } ?? name)
        setAccessibilityHelp(loc("home.tag.help \(name)"))
        needsDisplay = true
    }

    /// Updates the selection and hover state.
    func update(state: ItemVisualState, showsFocusRing: Bool) {
        guard state != self.state || showsFocusRing != self.showsFocusRing else { return }
        self.state = state
        self.showsFocusRing = showsFocusRing
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let entry else { return }
        let style = ItemStyle(state: state, environment: styleEnvironment, shape: .tile)
        let capsule = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
        if let fill = style.selectionFill {
            fill.setFill()
            capsule.fill()
        } else if let hover = style.hoverFill {
            hover.setFill()
            capsule.fill()
        } else if state.isDropTarget, let fill = style.dropTargetFill {
            fill.setFill()
            capsule.fill()
        }
        (state.isDropTarget ? Theme.dropTargetBorder : Theme.separator).setStroke()
        capsule.lineWidth = state.isDropTarget ? 2 : 1
        capsule.stroke()
        let emphasized = style.usesEmphasizedSelection
        let color = entry.item.tags.first?.color ?? .none
        let dotRect = NSRect(x: 10, y: ((bounds.height - 10) / 2).rounded(), width: 10, height: 10)
        let shape: TagDotShape = differentiatesWithoutColor ? TagDotShape(color) : .circle
        (color.systemColor ?? .systemGray).setFill() // lint:allow the tag palette
        shape.path(in: dotRect).fill()
        let nameColor = emphasized ? Theme.selectedText : style.nameColor
        let name = NSAttributedString(string: entry.item.displayName, attributes: [.font: font, .foregroundColor: nameColor])
        let nameSize = name.size()
        name.draw(at: NSPoint(x: dotRect.maxX + 6, y: ((bounds.height - nameSize.height) / 2).rounded()))
        if let count = entry.itemCount {
            let text = NSAttributedString(string: String(count), attributes: [.font: countFont, .foregroundColor: emphasized ? Theme.selectedText : style.secondaryTextColor])
            let size = text.size()
            text.draw(at: NSPoint(x: dotRect.maxX + 6 + nameSize.width + 6, y: ((bounds.height - size.height) / 2).rounded()))
        }
        // The ring is the system focus ring the page draws around ``focusRingRect`` (A11Y-G048).
        if showsFocusRing, styleEnvironment.increasesContrast {
            FocusRingSupport.drawContrastOutline(NSBezierPath(roundedRect: focusRingRect, xRadius: focusRingCornerRadius, yRadius: focusRingCornerRadius))
        }
    }

    /// The focus ring's shape: the capsule.
    var focusRingRect: NSRect { bounds.insetBy(dx: 0.5, dy: 0.5) }

    /// The corner radius of the focus ring.
    var focusRingCornerRadius: CGFloat { bounds.height / 2 }

    override func accessibilityPerformPress() -> Bool { onPress?() ?? false }

    override func accessibilityPerformShowMenu() -> Bool { onShowMenu?() ?? false }

    override func isAccessibilitySelected() -> Bool { state.isSelected }
}

// MARK: - List header

/// The column header of a Home list (D-28): Name, Date accessed, Location and the columns the
/// header menu adds, native header cells with the sort indicator of a header-click sort (Mac
/// extra, PANE-054). A click sorts, a secondary click opens the column menu.
@MainActor
final class HomeListHeaderView: NSView {
    /// The columns with their widths.
    private(set) var columns: [(key: PropertyKey, title: String, width: CGFloat, alignment: NSTextAlignment)] = []
    /// The sort shown (key and direction).
    private(set) var sort: ExplorerCore.SortDescriptor?
    /// A click on a column title.
    var onClick: (@MainActor (PropertyKey) -> Void)?
    /// A secondary click (the column menu).
    var onMenu: (@MainActor (NSEvent) -> Void)?
    private var elements: [NSAccessibilityElement] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(loc("home.list.columns"))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    /// Shows columns.
    func configure(columns: [(key: PropertyKey, title: String, width: CGFloat, alignment: NSTextAlignment)], sort: ExplorerCore.SortDescriptor?) {
        self.columns = columns
        self.sort = sort
        elements = columns.enumerated().map { index, column in
            let element = VirtualAccessibilityElement(host: self, role: .button) { [weak self] in self?.columnRect(index) ?? .zero }
            element.setAccessibilityLabel(column.title)
            element.setAccessibilityIndex(index)
            let key = column.key
            element.onPress = { [weak self] in
                self?.onClick?(key)
                return true
            }
            return element
        }
        needsDisplay = true
    }

    /// The column elements (the table's AXColumns and AXColumnHeaderUIElements).
    var columnElements: [NSAccessibilityElement] { elements }

    /// The x range of a column.
    func columnRect(_ index: Int) -> NSRect {
        var x: CGFloat = 0
        for (offset, column) in columns.enumerated() {
            if offset == index { return NSRect(x: x, y: 0, width: column.width, height: bounds.height) }
            x += column.width
        }
        return .zero
    }

    /// The header's text font.
    static let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)

    override func draw(_ dirtyRect: NSRect) {
        // Drawn like the Details header on the content background (header cells drawn outside a
        // table paint an opaque background in Dark Mode).
        let separator = Theme.separator
        for (index, column) in columns.enumerated() {
            let rect = columnRect(index)
            var textRect = rect.insetBy(dx: 6, dy: 0)
            let isSorted = sort?.key == column.key
            if isSorted { textRect.size.width -= 14 }
            let attributes: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: NSColor.secondaryLabelColor,
                                                             .paragraphStyle: Self.paragraph(column.alignment)]
            let title = NSAttributedString(string: column.title, attributes: attributes)
            let height = ceil(title.size().height)
            title.draw(with: NSRect(x: textRect.minX, y: ((bounds.height - height) / 2).rounded(), width: max(0, textRect.width), height: height),
                       options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
            if isSorted, let sort {
                let symbol = SymbolCatalog.image(sort.ascending ? "chevron.up" : "chevron.down", pointSize: 9, weight: .semibold)
                let size = symbol.size
                let tinted = NSImage(size: size, flipped: false) { bounds in
                    symbol.draw(in: bounds)
                    NSColor.secondaryLabelColor.set()
                    bounds.fill(using: .sourceIn)
                    return true
                }
                tinted.draw(in: NSRect(x: rect.maxX - size.width - 8, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height),
                            from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            if index < columns.count - 1 {
                separator.setFill()
                NSRect(x: rect.maxX - 1, y: 5, width: 1, height: max(0, bounds.height - 10)).fill()
            }
        }
        separator.setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
    }

    private static func paragraph(_ alignment: NSTextAlignment) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        return style
    }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            onMenu?(event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        guard let index = columns.indices.first(where: { columnRect($0).contains(point) }) else { return }
        onClick?(columns[index].key)
    }

    override func rightMouseDown(with event: NSEvent) {
        onMenu?(event)
    }

    override func accessibilityChildren() -> [Any]? { elements }
}

// MARK: - List row

/// A row of a Home list (PANE-045, PANE-046): the Details name cell (icon, name, tag dots,
/// inline rename) and value cells for the other columns, drawn with the Details row styles
/// (accent selection while the page has focus, hover fill, the system keyboard focus ring). An
/// `AXRow` with its cells.
@MainActor
final class HomeListRowView: NSView {
    /// The name cell.
    let nameCell = NameCellView(frame: .zero)
    /// The value cells, one per column after Name.
    private(set) var valueCells: [ValueCellView] = []
    /// The entry shown.
    private(set) var entry: HomeEntry?
    private var state = ItemVisualState()
    private var styleEnvironment = ItemStyle.Environment()
    /// Whether the row shows the keyboard focus ring (the page draws the system ring, A11Y-G048).
    private(set) var showsFocusRing = false
    private var widths: [CGFloat] = []
    /// Opens the row (AXPress).
    var onPress: (@MainActor () -> Bool)?
    /// Opens the row's context menu (AXShowMenu).
    var onShowMenu: (@MainActor () -> Bool)?
    /// Selects or deselects the row (VoiceOver).
    var onSelect: (@MainActor (Bool) -> Void)?
    /// The row index (AXIndex).
    var rowIndex = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(nameCell)
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        nameCell.renameField.flatMap { $0.hitTest(convert(point, to: $0.superview)) }
    }

    /// Shows an entry with its column values.
    func configure(entry: HomeEntry, values: [(text: String, spoken: String?, alignment: NSTextAlignment, toolTip: String?)], widths: [CGFloat],
                   state: ItemVisualState, environment: ItemStyle.Environment, showsFocusRing: Bool, fontSize: CGFloat) {
        self.entry = entry
        self.state = state
        styleEnvironment = environment
        self.showsFocusRing = showsFocusRing
        self.widths = widths
        while valueCells.count > values.count { valueCells.removeLast().removeFromSuperview() }
        while valueCells.count < values.count {
            let cell = ValueCellView(frame: .zero)
            addSubview(cell)
            valueCells.append(cell)
        }
        for (cell, value) in zip(valueCells, values) {
            cell.configure(text: value.text, spoken: value.spoken, alignment: value.alignment, fontSize: fontSize, toolTip: value.toolTip, state: state,
                           environment: environment)
        }
        applyBackgroundStyle()
        alphaValue = entry.isAvailable ? 1 : 0.5
        setAccessibilityIndex(rowIndex)
        needsLayout = true
        needsDisplay = true
    }

    /// Updates the selection and hover state.
    func update(state: ItemVisualState, showsFocusRing: Bool) {
        guard state != self.state || showsFocusRing != self.showsFocusRing else { return }
        self.state = state
        self.showsFocusRing = showsFocusRing
        nameCell.update(state: state)
        for cell in valueCells { cell.update(state: state) }
        applyBackgroundStyle()
        needsDisplay = true
    }

    private func applyBackgroundStyle() {
        let emphasized: NSView.BackgroundStyle = state.isSelected && state.isEmphasized ? .emphasized : .normal
        nameCell.backgroundStyle = emphasized
        for cell in valueCells { cell.backgroundStyle = emphasized }
    }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        for (index, width) in widths.enumerated() {
            let frame = NSRect(x: x, y: 0, width: width, height: bounds.height)
            if index == 0 { nameCell.frame = frame } else if valueCells.indices.contains(index - 1) { valueCells[index - 1].frame = frame }
            x += width
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let style = ItemStyle(state: state, environment: styleEnvironment, shape: .row)
        let rect = bounds
        if let fill = style.selectionFill {
            fill.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        } else if let hover = style.hoverFill {
            hover.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        }
        // The ring is the system focus ring the page draws around ``focusRingRect`` (A11Y-G048).
        if showsFocusRing, styleEnvironment.increasesContrast {
            FocusRingSupport.drawContrastOutline(NSBezierPath(roundedRect: focusRingRect, xRadius: Self.focusRingCornerRadius, yRadius: Self.focusRingCornerRadius))
        }
    }

    /// The focus ring's shape: the row's rounded rectangle.
    var focusRingRect: NSRect { bounds }

    /// The corner radius of the focus ring.
    static let focusRingCornerRadius: CGFloat = 4

    override func accessibilityChildren() -> [Any]? { [nameCell] + valueCells }

    /// Voice Control clicks the row's icon (A11Y-G061).
    override func accessibilityActivationPoint() -> NSPoint { nameCell.accessibilityActivationPoint() }

    override func accessibilityPerformPress() -> Bool { onPress?() ?? false }

    override func accessibilityPerformShowMenu() -> Bool { onShowMenu?() ?? false }

    override func isAccessibilitySelected() -> Bool { state.isSelected }

    override func setAccessibilitySelected(_ accessibilitySelected: Bool) { onSelect?(accessibilitySelected) }
}
