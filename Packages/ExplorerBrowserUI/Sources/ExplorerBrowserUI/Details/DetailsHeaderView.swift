import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The actions of the Details header that the view controller implements.
@MainActor
protocol DetailsHeaderActions: AnyObject {
    /// A header was clicked (sort, VIEW-040; ⇧ adds a sort key, VIEW-042).
    func headerClicked(_ key: PropertyKey, addingSortKey: Bool)
    /// The filter ▾ of a header was clicked (VIEW-060).
    func headerFilterClicked(_ key: PropertyKey, relativeTo rect: NSRect, in view: NSView)
    /// The select-all check box of the Name header was clicked (VIEW-191).
    func headerSelectAllClicked()
    /// The header menu was asked for (VIEW-021).
    func headerMenuRequested(_ key: PropertyKey?, invocation: ContextMenuPresenter.Invocation, in view: NSView)
    /// The mouse button was released after a click, a column move or a dragged divider (VIEW-025).
    func headerDidEndTracking()
    /// The keyboard left the header (↓, ⎋): focus the rows.
    func headerDidEndKeyboardFocus()
    /// Whether a column can move by `offset` places (Name stays first, VIEW-024).
    func headerCanMoveColumn(_ key: PropertyKey, by offset: Int) -> Bool
    /// Moves a column (Move Column Left/Right, A11Y-G043); returns whether it moved.
    func headerMoveColumn(_ key: PropertyKey, by offset: Int) -> Bool
}

/// The header cell of a Details column (VIEW-040, VIEW-042, VIEW-060, VIEW-191, A11Y-G004).
///
/// - The title lines up with the column's values: leading titles start where the value text
///   starts (the Name title at the icon), trailing titles (Size) end where the values end.
/// - The sort indicator sits at the trailing edge (Mac header look, VIEW-007); secondary and
///   tertiary sort keys show a smaller indicator with the level number.
/// - The filter ▾ appears while the header is hovered or keyboard-focused, and permanently while
///   the column is filtered (then drawn in the accent colour). It sits on the side opposite the
///   title's alignment (trailing for leading titles, leading for trailing titles), so showing it
///   never moves the title.
/// - The Name header draws the select-all check box with check-box selection on.
/// - Accessibility: the label ends with "sorted ascending" / "sorted descending", the sort
///   direction is reported, press sorts and Show Menu opens the header menu.
@MainActor
final class DetailsHeaderCell: NSTableHeaderCell {
    /// The column's property.
    var key: PropertyKey = .name
    /// The sort level (1 = primary) and direction, `nil` when the column is not a sort key.
    var sort: (level: Int, ascending: Bool)?
    /// Whether sort indicators are drawn (off for relevance-ordered search results, SRCH-025).
    var showsSortIndicator = true
    /// Whether the column can be filtered (Appendix C flag F).
    var isFilterable = false
    /// Whether a filter of the column is active.
    var isFilterActive = false
    /// The pointer is over the header.
    var isHovered = false
    /// The header has keyboard focus.
    var hasKeyboardFocus = false
    /// The select-all check box state (Name header with check boxes), `nil` when hidden.
    var selectAllState: MenuItemState.Check?
    /// The actions for accessibility.
    weak var actions: (any DetailsHeaderActions)?
    /// The header view (accessibility show-menu anchor).
    weak var headerView: NSTableHeaderView?
    /// The title's point size at the app's text size (A11Y-G081); 0 keeps AppKit's header font.
    /// AppKit gives header cells its own header font again whenever it tiles a view-based
    /// header, so the cell keeps this size. A plain value: see ``copy(with:)``.
    var titleFontSize: CGFloat = 0 {
        didSet { if titleFontSize > 0 { super.font = NSFont.systemFont(ofSize: titleFontSize) } }
    }

    override var font: NSFont? {
        get { titleFontSize > 0 ? NSFont.systemFont(ofSize: titleFontSize) : super.font }
        set { super.font = titleFontSize > 0 ? NSFont.systemFont(ofSize: titleFontSize) : newValue }
    }

    /// A header cell whose title ends with "…" when the column is too narrow (A11Y-G083): a
    /// header cell made with `init(textCell:)` wraps its title instead, and the header shows
    /// only the first line, cut without an ellipsis („Größ“ for „Größe“); the full title is the
    /// column's tooltip.
    override init(textCell string: String) {
        super.init(textCell: string)
        lineBreakMode = .byTruncatingTail
    }

    required init(coder: NSCoder) {
        super.init(coder: coder)
        lineBreakMode = .byTruncatingTail
    }

    /// A fresh cell with the same values. `NSCell` copies itself byte by byte (the header view
    /// copies a header cell for its filler area), which neither retains the Swift properties'
    /// references nor registers their weak references.
    override func copy(with zone: NSZone? = nil) -> Any {
        let copy = DetailsHeaderCell(textCell: stringValue)
        copy.alignment = alignment
        copy.lineBreakMode = lineBreakMode
        copy.titleFontSize = titleFontSize
        if titleFontSize == 0, let font = super.font { copy.font = font }
        copy.key = key
        copy.sort = sort
        copy.showsSortIndicator = showsSortIndicator
        copy.isFilterable = isFilterable
        copy.isFilterActive = isFilterActive
        copy.isHovered = isHovered
        copy.hasKeyboardFocus = hasKeyboardFocus
        copy.selectAllState = selectAllState
        copy.actions = actions
        copy.headerView = headerView
        return copy
    }

    /// The width reserved for the sort indicator.
    static let indicatorWidth: CGFloat = 14
    /// The width reserved for the filter glyph.
    static let filterWidth: CGFloat = 16
    /// The width reserved for the select-all check box.
    static let checkBoxWidth: CGFloat = 20

    /// The extra leading inset of a leading title, so it starts with the values below: value
    /// labels sit 4 pt into their cells (plus the label's own 2 pt), the Name cell's icon 4 pt;
    /// `NSTableHeaderCell` itself draws its title about 2 pt in.
    static func titleInset(for key: PropertyKey) -> CGFloat { key == .name ? 2 : 4 }

    /// The trailing inset of a trailing title (values end 6 pt before the cell edge; the header
    /// cell's own inset adds about 2 pt).
    static let trailingTitleInset: CGFloat = 4

    /// Whether the filter ▾ is drawn.
    var showsFilterGlyph: Bool { isFilterable && (isHovered || hasKeyboardFocus || isFilterActive) }

    /// Whether the title is aligned to the trailing edge (Size and other numeric columns).
    var hasTrailingTitle: Bool { alignment == .right }

    /// Whether the filter ▾ sits at the leading edge (for trailing titles, so it never covers or
    /// moves them).
    var filterIsLeading: Bool { isFilterable && hasTrailingTitle }

    /// The trailing space the indicators take.
    var trailingReserve: CGFloat {
        var width: CGFloat = hasTrailingTitle ? Self.trailingTitleInset : 4
        if sort != nil, showsSortIndicator { width += Self.indicatorWidth }
        if isFilterable, !filterIsLeading { width += Self.filterWidth }
        return width
    }

    /// The leading space the select-all box, a leading filter ▾ and the title inset take.
    var leadingReserve: CGFloat {
        var width: CGFloat = selectAllState == nil ? 0 : Self.checkBoxWidth
        if filterIsLeading { width += Self.filterWidth + 2 }
        if !hasTrailingTitle, selectAllState == nil { width += Self.titleInset(for: key) }
        return width
    }

    /// The filter glyph's rectangle in a cell frame.
    func filterRect(forBounds frame: NSRect) -> NSRect {
        guard isFilterable else { return .zero }
        if filterIsLeading {
            return NSRect(x: frame.minX + 2, y: frame.minY, width: Self.filterWidth, height: frame.height)
        }
        return NSRect(x: frame.maxX - Self.filterWidth - 2, y: frame.minY, width: Self.filterWidth, height: frame.height)
    }

    /// The sort indicator's rectangle in a cell frame.
    func indicatorRect(forBounds frame: NSRect) -> NSRect {
        guard sort != nil, showsSortIndicator else { return .zero }
        let filter = isFilterable && !filterIsLeading ? Self.filterWidth + 2 : 2
        return NSRect(x: frame.maxX - filter - Self.indicatorWidth, y: frame.minY, width: Self.indicatorWidth, height: frame.height)
    }

    /// The select-all check box rectangle in a cell frame.
    func checkBoxRect(forBounds frame: NSRect) -> NSRect {
        guard selectAllState != nil else { return .zero }
        return NSRect(x: frame.minX + 3, y: frame.minY, width: Self.checkBoxWidth - 4, height: frame.height)
    }

    /// The frame the title is drawn in (inside the reserves).
    func titleRect(forCellFrame cellFrame: NSRect) -> NSRect {
        var titleFrame = cellFrame
        titleFrame.origin.x += leadingReserve
        titleFrame.size.width = max(0, titleFrame.width - leadingReserve - trailingReserve)
        return titleFrame
    }

    override func sortIndicatorRect(forBounds rect: NSRect) -> NSRect { .zero }

    override func drawSortIndicator(withFrame cellFrame: NSRect, in controlView: NSView, ascending: Bool, priority: Int) {}

    override func drawInterior(withFrame cellFrame: NSRect, in controlView: NSView) {
        super.drawInterior(withFrame: titleRect(forCellFrame: cellFrame), in: controlView)
        if let selectAllState {
            drawSymbol(Self.checkBoxSymbol(selectAllState), in: checkBoxRect(forBounds: cellFrame), pointSize: 12, colors: Self.checkBoxColors(selectAllState))
        }
        if let sort, showsSortIndicator {
            let symbol = sort.ascending ? "chevron.up" : "chevron.down"
            let rect = indicatorRect(forBounds: cellFrame)
            if sort.level == 1 {
                drawSymbol(symbol, in: rect, pointSize: 9, color: .secondaryLabelColor)
            } else {
                drawSymbol(symbol, in: rect.insetBy(dx: 3, dy: 0).offsetBy(dx: -3, dy: 0), pointSize: 7, color: .tertiaryLabelColor)
                // The level digit is three quarters of the header text, so it grows with the text size (A11Y-G083).
                let levelSize = ((font?.pointSize ?? NSFont.smallSystemFontSize) * 0.75).rounded()
                let number = NSAttributedString(string: "\(sort.level)", attributes: [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: levelSize, weight: .semibold), .foregroundColor: NSColor.tertiaryLabelColor,
                ])
                let size = number.size()
                number.draw(at: NSPoint(x: rect.maxX - size.width - 1, y: rect.midY - size.height / 2))
            }
        }
        if showsFilterGlyph {
            drawSymbol(isFilterActive ? "line.3.horizontal.decrease.circle.fill" : "chevron.down", in: filterRect(forBounds: cellFrame),
                       pointSize: isFilterActive ? 11 : 9, color: isFilterActive ? .controlAccentColor : .secondaryLabelColor)
        }
    }

    private func drawSymbol(_ name: String, in rect: NSRect, pointSize: CGFloat, color: NSColor) {
        drawSymbol(name, in: rect, pointSize: pointSize, colors: [color])
    }

    /// Draws a symbol with palette colours: the glyph layer first, then its container (a filled
    /// square's checkmark or minus must not get the square's colour, or it disappears).
    private func drawSymbol(_ name: String, in rect: NSRect, pointSize: CGFloat, colors: [NSColor]) {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold).applying(NSImage.SymbolConfiguration(paletteColors: colors))
        guard let image = SymbolCatalog.image(name).withSymbolConfiguration(configuration) else { return }
        let size = image.size
        let target = NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The palette of a check-box state: an empty box in the secondary label colour, a checked
    /// or mixed box as a white mark on the accent colour (like a checked system check box).
    static func checkBoxColors(_ state: MenuItemState.Check) -> [NSColor] {
        switch state {
        case .off: [.secondaryLabelColor]
        case .on, .mixed: [.white, .controlAccentColor]
        }
    }

    /// The SF Symbol of a check-box state.
    static func checkBoxSymbol(_ state: MenuItemState.Check) -> String {
        switch state {
        case .off: "square"
        case .on: "checkmark.square.fill"
        case .mixed: "minus.square.fill"
        }
    }

    override var cellSize: NSSize {
        var size = super.cellSize
        size.width += leadingReserve + trailingReserve + 8
        return size
    }

    // MARK: Accessibility (A11Y-G004)

    /// "Name, sorted ascending" / „Name, aufsteigend sortiert“.
    override func accessibilityLabel() -> String? {
        guard let sort, sort.level == 1, showsSortIndicator else { return stringValue }
        return sort.ascending ? loc("header.accessibility.sortedAscending \(stringValue)") : loc("header.accessibility.sortedDescending \(stringValue)")
    }

    override func accessibilitySortDirection() -> NSAccessibilitySortDirection {
        guard let sort, sort.level == 1 else { return .unknown }
        return sort.ascending ? .ascending : .descending
    }

    override func accessibilityPerformPress() -> Bool {
        guard let actions else { return false }
        actions.headerClicked(key, addingSortKey: false)
        return true
    }

    /// Move Column Left / Move Column Right (A11Y-G043): the same moves as the header menu.
    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let actions else { return nil }
        let key = self.key
        var result: [NSAccessibilityCustomAction] = []
        for (command, offset) in [(CommandID.columnMoveLeft, -1), (CommandID.columnMoveRight, 1)] where actions.headerCanMoveColumn(key, by: offset) {
            result.append(NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: command))) { [weak actions] in
                MainActor.assumeIsolated { actions?.headerMoveColumn(key, by: offset) ?? false }
            })
        }
        return result
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let actions, let headerView else { return false }
        let rect = headerView.tableView.flatMap { table in
            table.tableColumns.firstIndex { $0.identifier.rawValue == key.rawValue }.map { headerView.headerRect(ofColumn: $0) }
        } ?? headerView.bounds
        actions.headerMenuRequested(key, invocation: .keyboard(anchorRect: rect, modifierFlags: []), in: headerView)
        return true
    }
}

/// The header view of the Details table: hover tracking for the filter ▾ (VIEW-060), clicks on
/// the ▾ and the select-all box, ⇧-click for multi-level sorting (VIEW-042), the header menu on
/// secondary click and ⌃-click (VIEW-021, A11Y-G113), and keyboard access: ←/→ move between
/// headers, Space/↩ sort, ⌥↓ opens the filter, ⇧⌘M/⇧F10/the Menu key/⌃↩ open the menu.
@MainActor
final class DetailsHeaderView: NSTableHeaderView {
    /// The controller.
    weak var actions: (any DetailsHeaderActions)?
    /// The app's accessibility state: with Keyboard navigation on, Tab and ⇧Tab stop at the
    /// headers (A11Y-G133, help rows K13 and K15).
    weak var accessibilityEnvironment: AccessibilityEnvironment?
    /// The column under the pointer.
    private(set) var hoveredColumn: Int?
    /// The keyboard-focused column.
    private(set) var focusedColumn: Int?
    /// Whether the last mouse-down in a header held ⇧ (the delegate's click then adds a key).
    private(set) var clickAddsSortKey = false
    private var trackingArea: NSTrackingArea?

    /// The header cell of a column.
    func cell(ofColumn column: Int) -> DetailsHeaderCell? {
        guard let tableView, tableView.tableColumns.indices.contains(column) else { return nil }
        return tableView.tableColumns[column].headerCell as? DetailsHeaderCell
    }

    /// The property of a column.
    func key(ofColumn column: Int) -> PropertyKey? { cell(ofColumn: column)?.key }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        setHoveredColumn(column(at: convert(event.locationInWindow, from: nil)))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        setHoveredColumn(nil)
    }

    /// Sets the hovered column (tracking and tests).
    func setHoveredColumn(_ column: Int?) {
        let resolved = column.flatMap { $0 >= 0 ? $0 : nil }
        guard resolved != hoveredColumn else { return }
        if let old = hoveredColumn { cell(ofColumn: old)?.isHovered = false }
        hoveredColumn = resolved
        if let resolved { cell(ofColumn: resolved)?.isHovered = true }
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let column = column(at: point)
        clickAddsSortKey = flags.contains(.shift)
        if column >= 0, let cell = cell(ofColumn: column) {
            let rect = headerRect(ofColumn: column)
            if cell.isFilterable, cell.filterRect(forBounds: rect).contains(point) {
                actions?.headerFilterClicked(cell.key, relativeTo: rect, in: self)
                return
            }
            if cell.selectAllState != nil, cell.checkBoxRect(forBounds: rect).contains(point) {
                actions?.headerSelectAllClicked()
                return
            }
        }
        super.mouseDown(with: event)
        actions?.headerDidEndTracking()
    }

    override func rightMouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let column = column(at: point)
        actions?.headerMenuRequested(column >= 0 ? key(ofColumn: column) : nil, invocation: .mouse(event), in: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }

    /// A Tab stop only with Keyboard navigation on (A11Y-G047), as the app's accessibility
    /// state reports it (tests and the hosted app inject it).
    override var canBecomeKeyView: Bool {
        accessibilityEnvironment?.snapshot.fullKeyboardAccessEnabled ?? NSApp?.isFullKeyboardAccessEnabled ?? false
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became, focusedColumn == nil, let tableView, !tableView.tableColumns.isEmpty { setFocusedColumn(0) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { setFocusedColumn(nil) }
        return resigned
    }

    /// Sets the keyboard-focused column.
    func setFocusedColumn(_ column: Int?) {
        if let old = focusedColumn { cell(ofColumn: old)?.hasKeyboardFocus = false }
        focusedColumn = column
        if let column { cell(ofColumn: column)?.hasKeyboardFocus = true }
        needsDisplay = true
        if let column, let cell = cell(ofColumn: column) {
            NSAccessibility.post(element: cell, notification: .focusedUIElementChanged)
        }
    }

    override func keyDown(with event: NSEvent) {
        guard let tableView, let focusedColumn else {
            super.keyDown(with: event)
            return
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let rect = headerRect(ofColumn: focusedColumn)
        switch KeyChordTranslation.chord(for: event) {
        case KeyChord(.leftArrow)?:
            setFocusedColumn(max(0, focusedColumn - 1))
        case KeyChord(.rightArrow)?:
            setFocusedColumn(min(tableView.tableColumns.count - 1, focusedColumn + 1))
        case KeyChord(.space)?, KeyChord(.return)?, KeyChord(.space, [.shift])?:
            if let key = key(ofColumn: focusedColumn) { actions?.headerClicked(key, addingSortKey: flags.contains(.shift)) }
        case KeyChord(.downArrow, [.option])?:
            if let key = key(ofColumn: focusedColumn), cell(ofColumn: focusedColumn)?.isFilterable == true {
                actions?.headerFilterClicked(key, relativeTo: rect, in: self)
            }
        case KeyChord(.character("m"), [.shift, .command])?, KeyChord(.function(10), [.shift])?, KeyChord(.menu)?, KeyChord(.return, [.control])?:
            actions?.headerMenuRequested(key(ofColumn: focusedColumn), invocation: .keyboard(anchorRect: rect, modifierFlags: flags), in: self)
        case KeyChord(.downArrow)?, KeyChord(.escape)?:
            actions?.headerDidEndKeyboardFocus()
        case KeyChord(.tab)?:
            // Back to the rows (the header's next key view).
            window?.selectNextKeyView(self)
        case KeyChord(.tab, [.shift])?:
            // On to the area before the content area.
            window?.selectPreviousKeyView(self)
        default:
            super.keyDown(with: event)
        }
    }

    override func drawFocusRingMask() {
        guard let focusedColumn else { return }
        headerRect(ofColumn: focusedColumn).insetBy(dx: 1, dy: 1).fill()
    }

    override var focusRingMaskBounds: NSRect {
        guard let focusedColumn, window?.firstResponder === self else { return .zero }
        return headerRect(ofColumn: focusedColumn)
    }
}
