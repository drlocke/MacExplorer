import AppKit
import Foundation

/// The check box of check-box selection (VIEW-191): top-left of the icon in icon layouts and
/// Tiles, before the icon in Details and Content, and the "select all" box of the Name header.
///
/// A real `NSButton` check box, so VoiceOver, Voice Control and Full Keyboard Access get the
/// standard check-box role; its hit area is at least 20 × 20 pt (A11Y-G066) and equals its
/// accessibility frame. Labels: "Select item" / „Objekt auswählen“, "Select all" / „Alle auswählen“.
/// Clicking it toggles the item like ⌘-click (``onToggle``); the owner keeps the state in sync
/// with the selection through ``check``.
///
/// ``isVisible(isHovered:isSelected:selectionIsEmpty:)`` implements the binding visibility rule.
@MainActor
public final class CheckboxOverlay: NSButton {
    /// What the box selects.
    public enum Kind: String, Hashable, Sendable {
        /// One item.
        case item
        /// Every visible item (the Name header box, with a mixed state for a partial selection).
        case selectAll

        /// The accessibility label.
        public var label: String {
            switch self {
            case .item: loc("design.checkbox.selectItem")
            case .selectAll: loc("design.checkbox.selectAll")
            }
        }
    }

    /// The kind.
    public let kind: Kind

    /// Called when the user toggles the box.
    public var onToggle: (@MainActor () -> Void)?

    /// A check box.
    public init(kind: Kind) {
        self.kind = kind
        super.init(frame: NSRect(x: 0, y: 0, width: Metrics.minimumHitTarget, height: Metrics.minimumHitTarget))
        setButtonType(.switch)
        title = ""
        allowsMixedState = kind == .selectAll
        imagePosition = .imageOnly
        target = self
        action = #selector(toggled(_:))
        setAccessibilityLabel(kind.label)
        setAccessibilityRole(.checkBox)
        focusRingType = .default
    }

    public required init?(coder: NSCoder) {
        kind = .item
        super.init(coder: coder)
    }

    /// The displayed state.
    public var check: MenuItemState.Check {
        get {
            switch state {
            case .on: .on
            case .mixed: .mixed
            default: .off
            }
        }
        set { state = newValue.controlState }
    }

    @objc private func toggled(_ sender: NSButton) {
        onToggle?()
    }

    /// The visibility rule of VIEW-191: visible on hover, on selected items, and on all items
    /// while the selection is not empty.
    public static func isVisible(isHovered: Bool, isSelected: Bool, selectionIsEmpty: Bool) -> Bool {
        isHovered || isSelected || !selectionIsEmpty
    }

    /// The header box state for a selection of `selected` of `total` visible items.
    public static func selectAllState(selected: Int, total: Int) -> MenuItemState.Check {
        guard total > 0, selected > 0 else { return .off }
        return selected >= total ? .on : .mixed
    }

    public override var intrinsicContentSize: NSSize {
        let size = super.intrinsicContentSize
        return NSSize(width: max(size.width, Metrics.minimumHitTarget), height: max(size.height, Metrics.minimumHitTarget))
    }
}
