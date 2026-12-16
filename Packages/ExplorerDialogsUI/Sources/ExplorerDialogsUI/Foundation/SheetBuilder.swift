import AppKit
import ExplorerDesign
import Foundation

/// The building blocks of MacExplorer's form sheets (Create Archive, Extract, Connect to Server,
/// Add Network Location, New from Template …): fields that never use a plain text cell for names
/// or paths (OPS-G001), pop-ups, the button row and the window.
@MainActor
enum SheetBuilder {
    /// A name or path field with the verbatim field editor.
    static func textField(_ text: String, policy: FileNameFieldEditor.InputPolicy, width: CGFloat, identifier: String, label: String,
                          placeholder: String? = nil) -> NSTextField {
        let field = NSTextField()
        let cell = FileNameTextFieldCell(textCell: text)
        cell.isEditable = true
        cell.isBezeled = true
        cell.isScrollable = true
        cell.wraps = false
        cell.inputPolicy = policy
        field.cell = cell
        field.stringValue = text
        field.bezelStyle = .roundedBezel
        field.placeholderString = placeholder
        field.setAccessibleName(label)
        field.setAccessibilityIdentifier(identifier)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        return field
    }

    /// A password field.
    static func secureField(width: CGFloat, identifier: String, label: String) -> NSSecureTextField {
        let field = NSSecureTextField()
        field.bezelStyle = .roundedBezel
        field.setAccessibleName(label)
        field.setAccessibilityIdentifier(identifier)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        return field
    }

    /// A pop-up button (the pop-up role, so Space and ↓ open it with Keyboard navigation, CMD-450).
    static func popUp(identifier: String, label: String, width: CGFloat? = nil) -> NSPopUpButton {
        let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
        popUp.autoenablesItems = false
        popUp.setAccessibleName(label)
        popUp.setAccessibilityIdentifier(identifier)
        if let width {
            popUp.translatesAutoresizingMaskIntoConstraints = false
            popUp.widthAnchor.constraint(equalToConstant: width).isActive = true
        }
        return popUp
    }

    /// Adds an item with a represented identifier.
    @discardableResult
    static func addItem(_ title: String, identifier: String, to popUp: NSPopUpButton, enabled: Bool = true, toolTip: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.representedObject = identifier
        item.isEnabled = enabled
        item.toolTip = toolTip
        popUp.menu?.addItem(item)
        return item
    }

    /// Selects the item with an identifier.
    static func select(_ identifier: String, in popUp: NSPopUpButton) {
        if let item = popUp.itemArray.first(where: { ($0.representedObject as? String) == identifier }) { popUp.select(item) }
    }

    /// The identifier of the selected item.
    static func selectedIdentifier(of popUp: NSPopUpButton) -> String? {
        popUp.selectedItem?.representedObject as? String
    }

    /// A secondary note that can show a validation problem.
    static func note(width: CGFloat, identifier: String) -> NSTextField {
        let field = FormGridView.note("", width: width)
        field.setAccessibilityIdentifier(identifier)
        field.isHidden = true
        return field
    }

    /// The identifier of button rows (``content(_:spacing:)`` stretches them to the trailing
    /// margin, so the buttons end where the widest row ends).
    static let buttonRowIdentifier = NSUserInterfaceItemIdentifier("sheet.buttonRow")

    /// The button row: `leading` views at the leading edge, the buttons trailing in macOS order;
    /// at least `width` wide.
    static func buttonRow(_ buttons: [DialogButton], leading: [NSView] = [], width: CGFloat) -> NSStackView {
        let row = NSStackView()
        row.identifier = buttonRowIdentifier
        row.orientation = .horizontal
        row.spacing = DialogMetrics.buttonSpacing
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(greaterThanOrEqualToConstant: width).isActive = true
        for view in leading { row.addView(view, in: .leading) }
        let ordered = DialogButtonSpec.macOrder(buttons.map(\.spec)).compactMap { spec in buttons.first { $0.spec.id == spec.id } }
        // Auxiliary buttons (Restore Defaults…, Back) sit at the leading edge (HIG).
        for button in ordered where button.spec.role == .auxiliary { row.addView(button, in: .leading) }
        for button in ordered where button.spec.role != .auxiliary { row.addView(button, in: .trailing) }
        return row
    }

    /// A vertical stack with the sheet margins.
    ///
    /// `NSStackView` places leading-aligned views with a low-priority (260) leading constraint
    /// and a `>= 0` trailing edge, so as a window's content view its fitting width left out the
    /// trailing margin and a window narrower than a row lost both margins ("Bezeichnung:" at the
    /// window edge, [+] cut off). Every view therefore gets required constraints that keep it
    /// inside the margins; the fitting size then includes them.
    static func content(_ views: [NSView], spacing: CGFloat = DialogMetrics.spacing + 4) -> NSStackView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = spacing
        stack.edgeInsets = NSEdgeInsets(top: DialogMetrics.margin, left: DialogMetrics.margin, bottom: DialogMetrics.margin, right: DialogMetrics.margin)
        keepInsideEdgeInsets(stack)
        return stack
    }

    /// Required constraints that keep `views` (subviews of `container`) at least the dialog
    /// margin away from its leading and trailing edges.
    static func keepInsideMargins(_ views: [NSView], of container: NSView, margin: CGFloat = DialogMetrics.margin) {
        keepInsideMargins(views, of: container, leading: margin, trailing: margin)
    }

    /// Required constraints that keep `views` inside `leading` and `trailing` insets of
    /// `container`; button rows end at the trailing inset (HIG: the default button in the
    /// corner).
    static func keepInsideMargins(_ views: [NSView], of container: NSView, leading: CGFloat, trailing: CGFloat) {
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            var constraints = [
                view.leadingAnchor.constraint(greaterThanOrEqualTo: container.leadingAnchor, constant: leading),
                view.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -trailing),
            ]
            if view.identifier == buttonRowIdentifier {
                constraints.append(view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -trailing))
            }
            for constraint in constraints { constraint.identifier = marginConstraintIdentifier }
            NSLayoutConstraint.activate(constraints)
        }
    }

    /// The identifier of the margin constraints (applied once per container).
    static let marginConstraintIdentifier = "sheet.margin"

    /// The same for a vertical stack that is a window's content: its arranged views stay inside
    /// its edge insets (``content(_:spacing:)`` explains why the stack alone does not ensure it).
    static func keepInsideEdgeInsets(_ stack: NSStackView) {
        guard stack.orientation == .vertical, !stack.constraints.contains(where: { $0.identifier == marginConstraintIdentifier }) else { return }
        keepInsideMargins(stack.arrangedSubviews, of: stack, leading: stack.edgeInsets.left, trailing: stack.edgeInsets.right)
    }

    /// The window of a sheet with its content; the cancel button answers ⎋ and ⌘.
    static func window(content: NSView, title: String, cancelButton: NSButton?, initialFirstResponder: NSView?) -> DialogWindow {
        let window = DialogWindow(contentView: content, title: title)
        window.cancelButton = cancelButton
        fitToContent(window)
        window.initialFirstResponder = initialFirstResponder
        return window
    }

    /// Sizes a sheet to its content's fitting size (after content that changes its width, such
    /// as a pull-down filled later).
    static func fitToContent(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        window.setContentSize(content.fittingSize)
    }
}
