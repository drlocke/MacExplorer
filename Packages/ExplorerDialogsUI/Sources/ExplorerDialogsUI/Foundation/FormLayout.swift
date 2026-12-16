import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The layout of MacExplorer's form-style dialogs and Properties tabs (HIG): a two-column grid
/// with trailing-aligned labels ("Size:") and leading-aligned values, separators between groups
/// and full-width rows for headers, check boxes and notes.
///
/// Every value is paired with its label for VoiceOver (A11Y-G015): the value's
/// `accessibilityTitleUIElement` is the label and its accessibility label repeats the label text,
/// so VoiceOver reads "Size, 1.50 MB (1,573,376 bytes)".
public final class FormGridView: NSView {
    /// The grid.
    public let grid: NSGridView
    /// The width of the value column.
    public let valueWidth: CGFloat
    /// The rows by identifier (tests and updates).
    public private(set) var rows: [String: FormRow] = [:]
    /// The identifiers in insertion order.
    public private(set) var rowOrder: [String] = []

    /// A form whose value column is `valueWidth` points wide.
    public init(valueWidth: CGFloat) {
        self.valueWidth = valueWidth
        grid = NSGridView(numberOfColumns: 2, rows: 0)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 6
        grid.columnSpacing = DialogMetrics.spacing
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.rowAlignment = .firstBaseline
        addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: leadingAnchor),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            grid.topAnchor.constraint(equalTo: topAnchor),
            grid.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        hideFromAccessibility()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Adds a labelled row; the value gets the label as its accessibility title.
    @discardableResult
    public func addRow(_ identifier: String, label: String, value: NSView) -> FormRow {
        let labelField = FormGridView.label(label)
        value.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let gridRow = grid.addRow(with: [labelField, value])
        gridRow.rowAlignment = .firstBaseline
        let row = FormRow(identifier: identifier, gridRow: gridRow, labelField: labelField, value: value)
        row.pairAccessibility()
        register(row)
        return row
    }

    /// Adds a row whose content spans both columns (headers, check boxes, notes).
    @discardableResult
    public func addFullWidthRow(_ identifier: String, view: NSView, indented: Bool = false) -> FormRow {
        let container: NSView
        if indented {
            let stack = NSStackView(views: [view])
            stack.edgeInsets = NSEdgeInsets(top: 0, left: 16, bottom: 0, right: 0)
            container = stack
        } else {
            container = view
        }
        let gridRow = grid.addRow(with: [container])
        gridRow.mergeCells(in: NSRange(location: 0, length: 2))
        gridRow.cell(at: 0).xPlacement = .leading
        let row = FormRow(identifier: identifier, gridRow: gridRow, labelField: nil, value: view)
        register(row)
        return row
    }

    /// Adds a row whose value sits in the value column without a label (a second button row).
    @discardableResult
    public func addValueOnlyRow(_ identifier: String, value: NSView) -> FormRow {
        let gridRow = grid.addRow(with: [NSGridCell.emptyContentView, value])
        let row = FormRow(identifier: identifier, gridRow: gridRow, labelField: nil, value: value)
        register(row)
        return row
    }

    /// Adds a horizontal separator between groups.
    @discardableResult
    public func addSeparator(_ identifier: String) -> FormRow {
        let box = NSBox()
        box.boxType = .separator
        box.translatesAutoresizingMaskIntoConstraints = false
        let gridRow = grid.addRow(with: [box])
        gridRow.mergeCells(in: NSRange(location: 0, length: 2))
        gridRow.topPadding = 4
        gridRow.bottomPadding = 4
        gridRow.cell(at: 0).xPlacement = .fill
        let row = FormRow(identifier: identifier, gridRow: gridRow, labelField: nil, value: box)
        register(row)
        return row
    }

    /// Shows or hides a row.
    public func setHidden(_ hidden: Bool, row identifier: String) {
        rows[identifier]?.gridRow.isHidden = hidden
    }

    /// Whether a row is shown.
    public func isShown(_ identifier: String) -> Bool {
        guard let row = rows[identifier] else { return false }
        return !row.gridRow.isHidden
    }

    /// The identifiers of the visible rows in order.
    public var visibleRowIdentifiers: [String] {
        rowOrder.filter { rows[$0].map { !$0.gridRow.isHidden } ?? false }
    }

    private func register(_ row: FormRow) {
        rows[row.identifier] = row
        rowOrder.append(row.identifier)
        row.value.setAccessibilityIdentifier(row.value.accessibilityIdentifier().isEmpty ? "form.\(row.identifier)" : row.value.accessibilityIdentifier())
    }

    // MARK: Factories

    /// A trailing-aligned row label ("Size:").
    public static func label(_ text: String) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        field.textColor = .secondaryLabelColor
        field.setContentCompressionResistancePriority(.required, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .horizontal)
        return field
    }

    /// A selectable, wrapping value text (read-only values are selectable, A11Y-G015); it wraps
    /// at `width` points at 100 % and at a width that grows with the app text size.
    public static func value(_ text: String = "", width: CGFloat, selectable: Bool = true) -> NSTextField {
        let field = FormValueField(wrappingLabelWithString: text)
        field.isSelectable = selectable
        field.lineBreakMode = .byCharWrapping
        field.setContentCompressionResistancePriority(FormValueField.horizontalCompressionResistance, for: .horizontal)
        field.translatesAutoresizingMaskIntoConstraints = false
        let limit = field.widthAnchor.constraint(lessThanOrEqualToConstant: width)
        limit.isActive = true
        field.setDesignWidth(width, limit: limit)
        return field
    }

    /// A bold section heading exposed as an AX heading (A11Y-G015: section titles are headings).
    public static func heading(_ text: String) -> NSTextField {
        let field = HeadingLabel(labelWithString: text)
        field.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        return field
    }

    /// A secondary note in small type (its wrapping width grows with the app text size).
    public static func note(_ text: String, width: CGFloat) -> NSTextField {
        let field = FormValueField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        field.isSelectable = true
        field.setDesignWidth(width, limit: nil)
        return field
    }

    /// A horizontal stack of controls with standard spacing.
    public static func row(_ views: [NSView], spacing: CGFloat = DialogMetrics.spacing) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .horizontal
        stack.alignment = .firstBaseline
        stack.spacing = spacing
        return stack
    }

    /// A vertical stack of controls.
    public static func column(_ views: [NSView], spacing: CGFloat = 6) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        return stack
    }
}

/// A wrapping value or note of a form. Its wrapping width grows with the app text size, so a
/// value keeps about the lines it has at 100 % and a dialog grows in both directions instead of
/// only downwards (A11Y-G083: Properties ▸ General at 225 % otherwise outgrew the screen).
public final class FormValueField: NSTextField, DialogTextScaleObserving {
    /// How hard a value resists being narrower than its text or its wrapping width, whichever is
    /// smaller (its intrinsic width). Its line count and height are those of that width, so a
    /// value squeezed below it is cut off instead of wrapping onto another line. A grid column
    /// and the stacks in it pull themselves to their narrowest content at `defaultHigh` (750,
    /// measured: at that priority or below Properties ▸ General of the startup disk at 225 %
    /// narrowed its capacity values to the FileVault button or to the next shorter value and cut
    /// their second line, A11Y-G083), so a value resists just above it; required widths (a fixed
    /// sheet, the window's size) still win.
    public static let horizontalCompressionResistance = NSLayoutConstraint.Priority(NSLayoutConstraint.Priority.defaultHigh.rawValue + 1)

    /// The wrapping width at 100 %.
    public private(set) var designWidth: CGFloat = 0
    private var widthLimit: NSLayoutConstraint?

    /// Sets the wrapping width at 100 % and the constraint that caps the field's width with it.
    func setDesignWidth(_ width: CGFloat, limit: NSLayoutConstraint?) {
        designWidth = width
        widthLimit = limit
        preferredMaxLayoutWidth = width
    }

    public func dialogTextScaleDidChange(to factor: Double) {
        guard designWidth > 0 else { return }
        let width = (designWidth * CGFloat(max(1, factor))).rounded()
        guard width != preferredMaxLayoutWidth else { return }
        preferredMaxLayoutWidth = width
        widthLimit?.constant = width
        invalidateIntrinsicContentSize()
    }
}

/// One row of a ``FormGridView``.
@MainActor
public final class FormRow {
    /// The row identifier.
    public let identifier: String
    /// The grid row.
    public let gridRow: NSGridRow
    /// The label, `nil` for full-width rows.
    public let labelField: NSTextField?
    /// The value view.
    public let value: NSView

    init(identifier: String, gridRow: NSGridRow, labelField: NSTextField?, value: NSView) {
        self.identifier = identifier
        self.gridRow = gridRow
        self.labelField = labelField
        self.value = value
    }

    /// The label text without the trailing colon (the spoken title).
    public var spokenLabel: String {
        guard let text = labelField?.stringValue else { return "" }
        return text.hasSuffix(":") ? String(text.dropLast()) : text
    }

    /// Pairs the value with its label for VoiceOver.
    func pairAccessibility() {
        guard let labelField else { return }
        labelField.hideFromAccessibility()
        value.setAccessibilityTitleUIElement(labelField)
        if value.accessibilityLabel()?.isEmpty ?? true {
            value.setAccessibleName(spokenLabel)
        }
    }

    /// The value as a text field (text rows).
    public var textField: NSTextField? { value as? NSTextField }

    /// Sets the text of a text row.
    public func setText(_ text: String) {
        (value as? NSTextField)?.stringValue = text
    }
}

/// A label that VoiceOver reads as a heading (A11Y-G015).
public final class HeadingLabel: NSTextField {
    /// `NSAccessibilityHeadingRole`.
    static let headingRole = NSAccessibility.Role(rawValue: "AXHeading")
    /// `NSAccessibilityHeadingLevelAttribute`.
    nonisolated static let headingLevelAttribute = "AXHeadingLevel"

    public override func accessibilityRole() -> NSAccessibility.Role? { Self.headingRole }

    /// The heading level (section headings are level 2).
    var accessibilityHeadingLevel: Int { 2 }

    // AXHeadingLevel can only be exposed through the deprecated attribute accessor (INSIGHTS).
    @available(macOS, deprecated: 10.10)
    public nonisolated override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute.rawValue == Self.headingLevelAttribute { return 2 }
        return super.accessibilityAttributeValue(attribute)
    }
}

/// A disclosure triangle with a clickable title that shows or hides a group ("More dates",
/// "More Info", "More details", "Recent activity").
///
/// For assistive apps the row is one disclosure triangle (A11Y-G060, A11Y-G066): the triangle's
/// cell is named with the title and reports the whole row (triangle and title, at least
/// 20 pt high) as its frame, and the title is hidden. A click anywhere on the row toggles it;
/// the triangle keeps the keyboard focus (Space toggles it).
public final class DisclosureRow: NSStackView {
    /// The triangle.
    public let triangle: NSButton
    /// The title.
    public let titleButton: NSButton
    /// Called with the new state.
    public var onToggle: ((Bool) -> Void)?

    /// A disclosure row titled `title`.
    public init(title: String, identifier: String) {
        triangle = NSButton(frame: .zero)
        titleButton = NSButton(title: title, target: nil, action: nil)
        super.init(frame: .zero)
        let cell = RowDisclosureCell(textCell: "")
        cell.row = self
        triangle.cell = cell
        triangle.bezelStyle = .disclosure
        triangle.setButtonType(.pushOnPushOff)
        triangle.title = ""
        triangle.state = .off
        triangle.setAccessibilityIdentifier(identifier)
        titleButton.isBordered = false
        titleButton.refusesFirstResponder = true
        titleButton.hideFromAccessibility()
        triangle.target = self
        triangle.action = #selector(toggled(_:))
        titleButton.target = self
        titleButton.action = #selector(titleClicked(_:))
        orientation = .horizontal
        alignment = .centerY
        spacing = 4
        addArrangedSubview(triangle)
        addArrangedSubview(titleButton)
        heightAnchor.constraint(greaterThanOrEqualToConstant: Metrics.minimumHitTarget).isActive = true
        setTitle(title)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// The title ("More details" ↔ "Fewer details"), also the triangle's accessible name.
    public var title: String { titleButton.title }

    /// Changes the title and the accessible name with it.
    public func setTitle(_ title: String) {
        titleButton.title = title
        triangle.setAccessibleName(title)
    }

    /// Whether the group is shown.
    public var isExpanded: Bool {
        get { triangle.state == .on }
        set {
            triangle.state = newValue ? .on : .off
            onToggle?(newValue)
        }
    }

    /// Shows the state without calling ``onToggle`` (the owner's model changed).
    public func show(expanded: Bool) {
        triangle.state = expanded ? .on : .off
    }

    /// A click on the row outside the triangle and the title (the spacing, the margins of the
    /// 20-pt row) toggles it too.
    public override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return super.mouseDown(with: event) }
        isExpanded.toggle()
    }

    @objc private func toggled(_ sender: NSButton) {
        onToggle?(sender.state == .on)
    }

    @objc private func titleClicked(_ sender: NSButton) {
        isExpanded.toggle()
    }
}

/// The cell of a ``DisclosureRow``'s triangle: its accessibility frame is the whole row, so the
/// hit region assistive apps see covers the triangle and its title (A11Y-G066).
final class RowDisclosureCell: NSButtonCell {
    weak var row: NSView?

    override func accessibilityFrame() -> NSRect {
        guard let row, let window = row.window else { return super.accessibilityFrame() }
        return window.convertToScreen(row.convert(row.bounds, to: nil))
    }
}

extension NSView {
    /// Every descendant view, depth first (lookups by accessibility identifier).
    var descendants: [NSView] { subviews + subviews.flatMap(\.descendants) }

    /// The descendant with an accessibility identifier.
    func descendant(identifier: String) -> NSView? {
        if accessibilityIdentifier() == identifier { return self }
        return descendants.first { $0.accessibilityIdentifier() == identifier }
    }
}

/// A push button with a title, target and action and an accessibility identifier.
@MainActor
func makeButton(_ title: String, identifier: String, target: AnyObject?, action: Selector?, help: String? = nil) -> NSButton {
    let button = NSButton(title: title, target: target, action: action)
    button.bezelStyle = .push
    button.setAccessibilityIdentifier(identifier)
    if let help {
        button.toolTip = help
        button.setAccessibilityHelp(help)
    }
    return button
}

/// Gives an icon-only control at least `edge` × `edge` points, the hit target of A11Y-G066
/// (the bezel or the borderless image stays centred in the larger frame).
@MainActor
func sizeToHitTarget(_ control: NSControl, edge: CGFloat = DialogMetrics.iconButtonEdge) {
    control.translatesAutoresizingMaskIntoConstraints = false
    control.widthAnchor.constraint(greaterThanOrEqualToConstant: edge).isActive = true
    control.heightAnchor.constraint(greaterThanOrEqualToConstant: edge).isActive = true
}

/// A check box with a title, target and action and an accessibility identifier.
@MainActor
func makeCheckbox(_ title: String, identifier: String, target: AnyObject?, action: Selector?, help: String? = nil) -> NSButton {
    let box = NSButton(checkboxWithTitle: title, target: target, action: action)
    box.setAccessibilityIdentifier(identifier)
    if let help {
        box.toolTip = help
        box.setAccessibilityHelp(help)
    }
    return box
}

extension URL {
    /// The normalized POSIX path (keys, comparisons): no trailing slash, standardized.
    nonisolated var dialogPath: String { Location.normalizedPath(path(percentEncoded: false)) }
}
