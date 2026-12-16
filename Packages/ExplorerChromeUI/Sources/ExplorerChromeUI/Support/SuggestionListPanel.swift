import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// One row of a suggestion list (address bar AutoSuggest, search suggestions).
nonisolated struct SuggestionRow: Hashable {
    /// How a row is drawn.
    enum Style: Hashable {
        /// A selectable entry.
        case entry
        /// A section header ("Recent searches", "Tags").
        case header
    }

    var id: String
    var style: Style
    var title: String
    /// The highlighted range of the title (matched text).
    var highlight: NSRange?
    /// Dimmed text after the title (a path).
    var detail: String
    /// A badge at the trailing end ("History", "Folder", a count).
    var badge: String
    /// The icon.
    var image: NSImage?
    /// A trailing ⓧ removes the entry (history rows, NAV-064, SRCH-085).
    var isRemovable: Bool

    var isSelectable: Bool { style == .entry }

    /// The spoken label: title, detail and badge.
    var accessibilityLabel: String {
        [title, detail, badge].filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The table of a suggestion list: middle-click chooses a row with ⌘ semantics (a new tab).
@MainActor
final class SuggestionTableView: NSTableView {
    var onMiddleClick: ((Int) -> Void)?
    var onRowClick: ((Int, NSEvent.ModifierFlags) -> Void)?
    /// The context menu of a row (SRCH-088: Open File Location on file suggestions).
    var rowMenu: ((Int) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return nil }
        return rowMenu?(row)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseUp(with: event)
            return
        }
        let row = row(at: convert(event.locationInWindow, from: nil))
        if row >= 0 { onMiddleClick?(row) }
    }

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard row >= 0 else { return }
        onRowClick?(row, event.modifierFlags)
    }

    override var acceptsFirstResponder: Bool { false }
    override var needsPanelToBecomeKey: Bool { false }
}

/// The borderless, non-activating list below a field (NAV-060, SRCH-005): a child panel of the
/// browser window with a table; keyboard focus stays in the field, which forwards ↑/↓, ↩, ⎋, ⌦.
@MainActor
final class SuggestionListPanel: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    /// The rows.
    private(set) var rows: [SuggestionRow] = []
    /// The highlighted row.
    private(set) var selectedIndex: Int?
    /// A row was chosen (click, ↩); the modifiers decide new tab or window.
    var onChoose: ((Int, CommandModifiers) -> Void)?
    /// A removable row's ⓧ or ⌦/⌫ was used.
    var onRemove: ((Int) -> Void)?
    /// The highlight moved (`nil` = back in the text).
    var onSelectionChange: ((Int?) -> Void)?
    /// The context menu of a row (`nil`: none).
    var rowMenu: ((Int) -> NSMenu?)? {
        get { tableView.rowMenu }
        set { tableView.rowMenu = newValue }
    }
    /// The accessibility label of the list ("Suggestions").
    var accessibilityLabel = loc("suggestions.accessibility.label")

    let environment: AccessibilityEnvironment
    private var panel: NSPanel?
    private let tableView = SuggestionTableView()
    private let scrollView = NSScrollView()
    private var hoveredRow: Int?

    /// Row heights at 100 %.
    static let rowHeight: CGFloat = 24
    static let headerHeight: CGFloat = 22

    /// The app's text scale (A11Y-G081), read whenever rows are set or the list is shown: the
    /// rows' fonts, icons and heights grow with it.
    var textScale: () -> Double = { 1 }
    /// The text scale the rows are drawn at.
    private(set) var appliedTextScale: Double = 1

    /// The height of a suggestion row at a text scale: 24 pt, taller when the body text needs it.
    static func rowHeight(forTextScale scale: Double) -> CGFloat {
        max(rowHeight, SuggestionCellView.lineHeight(of: Typography(scale: scale).font(.body)) + 8)
    }

    /// The height of a section heading at a text scale.
    static func headerHeight(forTextScale scale: Double) -> CGFloat {
        max(headerHeight, SuggestionCellView.lineHeight(of: SuggestionCellView.headerFont(textScale: scale)) + 8)
    }

    /// The height of a row at the applied text scale.
    private func height(of row: SuggestionRow) -> CGFloat {
        row.style == .header ? Self.headerHeight(forTextScale: appliedTextScale) : Self.rowHeight(forTextScale: appliedTextScale)
    }

    /// Takes the current text scale; a change reloads the rows.
    private func updateTextScale() {
        let scale = TextScale.clamped(textScale())
        guard scale != appliedTextScale else { return }
        appliedTextScale = scale
        tableView.reloadData()
    }
    /// The most rows shown without scrolling.
    static let visibleRowLimit = 12

    init(environment: AccessibilityEnvironment) {
        self.environment = environment
        super.init()
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("suggestion"))
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = .clear
        tableView.style = .plain
        tableView.selectionHighlightStyle = .regular
        tableView.dataSource = self
        tableView.delegate = self
        tableView.allowsTypeSelect = false
        tableView.setAccessibilityLabel(accessibilityLabel)
        tableView.setAccessibilityRole(.list)
        tableView.onRowClick = { [weak self] row, flags in
            guard let self, self.rows.indices.contains(row), self.rows[row].isSelectable else { return }
            self.onChoose?(row, CommandModifiers(flags))
        }
        tableView.onMiddleClick = { [weak self] row in
            guard let self, self.rows.indices.contains(row), self.rows[row].isSelectable else { return }
            self.onChoose?(row, [.command])
        }
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
    }

    /// Whether the list is shown.
    var isVisible: Bool { panel?.isVisible ?? false }

    /// The panel (tests read its frame).
    var window: NSWindow? { panel }

    /// The table (tests).
    var table: NSTableView { tableView }

    /// Replaces the rows; the highlight is cleared.
    func setRows(_ newRows: [SuggestionRow]) {
        rows = newRows
        selectedIndex = nil
        appliedTextScale = TextScale.clamped(textScale())
        tableView.reloadData()
        tableView.deselectAll(nil)
        resizePanel()
    }

    /// Shows the list below `view` with at least `minimumWidth`.
    func show(below view: NSView, minimumWidth: CGFloat = 0) {
        guard let parent = view.window, !rows.isEmpty else {
            hide()
            return
        }
        let panel = panel ?? makePanel()
        anchor = (view, minimumWidth)
        updateTextScale()
        resizePanel()
        if panel.parent == nil { parent.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
        NSAccessibility.post(element: tableView, notification: .layoutChanged)
    }

    private var anchor: (view: NSView, minimumWidth: CGFloat)?

    private func resizePanel() {
        guard let panel, let (view, minimumWidth) = anchor, let parent = view.window else { return }
        let height = rows.prefix(Self.visibleRowLimit).reduce(CGFloat(8)) { $0 + self.height(of: $1) }
        let width = max(view.bounds.width, minimumWidth)
        let rectInWindow = view.convert(view.bounds, to: nil)
        let screenRect = parent.convertToScreen(rectInWindow)
        let x = view.userInterfaceLayoutDirection == .rightToLeft ? screenRect.maxX - width : screenRect.minX
        panel.setFrame(NSRect(x: x, y: screenRect.minY - height - 4, width: width, height: height), display: true)
    }

    /// Hides the list.
    func hide() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        selectedIndex = nil
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 200), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.worksWhenModal = true
        let surface = GlassSurfaceView(material: .popover, environment: environment)
        surface.cornerRadius = Metrics.hudCornerRadius
        let content = NSView()
        scrollView.frame = content.bounds.insetBy(dx: 0, dy: 4)
        scrollView.autoresizingMask = [.width, .height]
        content.addSubview(scrollView)
        surface.contentView = content
        panel.contentView = surface
        panel.setAccessibilityElement(false)
        self.panel = panel
        return panel
    }

    // MARK: Keyboard

    /// Moves the highlight (↓/↑); ↑ on the first row returns to the text (`nil`).
    @discardableResult
    func moveSelection(down: Bool) -> Int? {
        let selectable = rows.indices.filter { rows[$0].isSelectable }
        guard !selectable.isEmpty else { return nil }
        let next: Int?
        if let current = selectedIndex, let position = selectable.firstIndex(of: current) {
            if down {
                next = position + 1 < selectable.count ? selectable[position + 1] : current
            } else {
                next = position > 0 ? selectable[position - 1] : nil
            }
        } else {
            next = down ? selectable.first : nil
        }
        select(next)
        return next
    }

    /// Highlights a row (`nil` clears).
    func select(_ index: Int?) {
        selectedIndex = index
        if let index {
            tableView.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
            tableView.scrollRowToVisible(index)
            if let cell = tableView.view(atColumn: 0, row: index, makeIfNecessary: false) {
                NSAccessibility.post(element: cell, notification: .focusedUIElementChanged)
            }
        } else {
            tableView.deselectAll(nil)
        }
        reloadAffordances()
        onSelectionChange?(index)
    }

    /// Removes the highlighted row when it is removable (⌦/⌫); the highlight moves to the next row.
    @discardableResult
    func removeSelected() -> Bool {
        guard let index = selectedIndex, rows.indices.contains(index), rows[index].isRemovable else { return false }
        onRemove?(index)
        return true
    }

    /// Removes a row after its entry was deleted, keeping the highlight on the next row.
    func removeRow(at index: Int) {
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
        tableView.reloadData()
        let next = rows.indices.contains(index) && rows[index].isSelectable ? index : rows.indices.last(where: { rows[$0].isSelectable })
        if rows.isEmpty { hide() } else { resizePanel() }
        select(next)
    }

    private func reloadAffordances() {
        tableView.enumerateAvailableRowViews { rowView, row in
            (rowView.view(atColumn: 0) as? SuggestionCellView)?.showsRemoveButton = self.rows.indices.contains(row)
                && self.rows[row].isRemovable && (row == self.selectedIndex || row == self.hoveredRow)
        }
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        height(of: rows[row])
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { rows[row].isSelectable }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool { false }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("SuggestionCell")
        let cell = (tableView.makeView(withIdentifier: identifier, owner: nil) as? SuggestionCellView) ?? SuggestionCellView()
        cell.identifier = identifier
        cell.configure(rows[row], textScale: appliedTextScale)
        cell.onRemove = { [weak self, weak cell] in
            guard let self, let cell else { return }
            let index = tableView.row(for: cell)
            if index >= 0 { self.onRemove?(index) }
        }
        cell.onHover = { [weak self, weak cell] hovered in
            guard let self, let cell else { return }
            let index = tableView.row(for: cell)
            self.hoveredRow = hovered ? index : (self.hoveredRow == index ? nil : self.hoveredRow)
            self.reloadAffordances()
        }
        cell.showsRemoveButton = rows[row].isRemovable && (row == selectedIndex || row == hoveredRow)
        return cell
    }
}

/// A suggestion row: icon, title (matched text bold), dimmed detail, badge, and ⓧ for
/// removable entries.
@MainActor
final class SuggestionCellView: NSTableCellView {
    private let iconView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let badgeField = NSTextField(labelWithString: "")
    private let removeButton = AccessibleButton(symbolName: "xmark.circle.fill", label: AccessibleControlLabel(label: loc("suggestions.remove")))
    private var hoverTracker: HoverTracker?
    var onRemove: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    var showsRemoveButton = false {
        didSet {
            removeButton.isHidden = !showsRemoveButton
            badgeField.isHidden = showsRemoveButton
        }
    }
    private var isHeader = false

    init() {
        super.init(frame: .zero)
        iconView.imageScaling = .scaleProportionallyDown
        iconView.setAccessibilityElement(false)
        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.setAccessibilityElement(false)
        badgeField.textColor = .tertiaryLabelColor
        badgeField.alignment = .right
        badgeField.setAccessibilityElement(false)
        removeButton.target = self
        removeButton.action = #selector(removeClicked(_:))
        removeButton.isHidden = true
        removeButton.contentTintColor = .secondaryLabelColor
        for view in [iconView, titleField, badgeField, removeButton] { addSubview(view) }
        imageView = iconView
        textField = titleField
        hoverTracker = HoverTracker(view: self, activeInKeyWindowOnly: false)
        hoverTracker?.onChange = { [weak self] hovered in self?.onHover?(hovered) }
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    /// The font of a section heading (the small system size, semibold) at a text scale.
    static func headerFont(textScale: Double) -> NSFont {
        NSFont.systemFont(ofSize: (NSFont.smallSystemFontSize * CGFloat(TextScale.clamped(textScale))).rounded(), weight: .semibold)
    }

    /// The height of one line of a font.
    static func lineHeight(of font: NSFont) -> CGFloat {
        ceil(font.ascender - font.descender + font.leading)
    }

    /// The edge of the row's icon (16 pt at 100 %).
    private(set) var iconSize: CGFloat = 16

    func configure(_ row: SuggestionRow, textScale: Double = 1) {
        isHeader = row.style == .header
        iconView.image = row.image
        iconView.isHidden = row.image == nil || isHeader
        let typography = Typography(scale: textScale)
        iconSize = (16 * CGFloat(typography.scale)).rounded()
        badgeField.font = typography.font(.secondary)
        let font = isHeader ? Self.headerFont(textScale: textScale) : typography.font(.body)
        let text = NSMutableAttributedString(string: row.title, attributes: [.font: font, .foregroundColor: isHeader ? NSColor.secondaryLabelColor : NSColor.labelColor])
        if let highlight = row.highlight, NSMaxRange(highlight) <= text.length {
            text.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: font.pointSize), range: highlight)
        }
        if !row.detail.isEmpty {
            text.append(NSAttributedString(string: "  " + row.detail, attributes: [.font: typography.font(.secondary), .foregroundColor: NSColor.secondaryLabelColor]))
        }
        titleField.attributedStringValue = text
        badgeField.stringValue = row.badge
        setAccessibilityLabel(row.accessibilityLabel)
        if row.isRemovable {
            setAccessibilityCustomActions([NSAccessibilityCustomAction(name: loc("suggestions.remove")) { [weak self] in
                self?.onRemove?()
                return true
            }])
        } else {
            setAccessibilityCustomActions(nil)
        }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        var x: CGFloat = 10
        if !iconView.isHidden {
            iconView.frame = NSRect(x: x, y: (height - iconSize) / 2, width: iconSize, height: iconSize)
            x += iconSize + 6
        }
        let trailing: CGFloat = 10
        let badgeWidth = min(badgeField.fittingTextWidth, 120)
        let badgeHeight = ceil(badgeField.intrinsicContentSize.height)
        removeButton.frame = NSRect(x: bounds.width - trailing - 18, y: (height - 18) / 2, width: 18, height: 18)
        badgeField.frame = NSRect(x: bounds.width - trailing - badgeWidth, y: (height - badgeHeight) / 2, width: badgeWidth, height: badgeHeight)
        let titleWidth = max(bounds.width - x - trailing - max(badgeWidth, 18) - 8, 0)
        let titleHeight = ceil(titleField.intrinsicContentSize.height)
        titleField.frame = NSRect(x: x, y: (height - titleHeight) / 2, width: titleWidth, height: titleHeight)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        hoverTracker?.install()
    }

    @objc private func removeClicked(_ sender: Any?) {
        onRemove?()
    }
}
