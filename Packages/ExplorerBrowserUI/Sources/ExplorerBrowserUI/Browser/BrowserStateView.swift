import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The overlay of the content area that shows a ``BrowserContentState`` with Design's
/// ``EmptyStateView``: near the top centre below the Details header for empty and no-match
/// states, centred for placeholders. Clicks and drags outside the buttons fall through to the
/// item view below, so the whole area of a write-only folder stays a drop target (NAV-G023).
@MainActor
final class BrowserStateView: NSView {
    /// The state shown.
    private(set) var state: BrowserContentState = .items
    /// The Design view of the state.
    private(set) var emptyStateView: EmptyStateView?
    /// Performs a button's action.
    var onAction: (@MainActor (ContentStateAction) -> Void)?
    /// Whether a button's action can run now (a command the dispatcher disables keeps its
    /// button, dimmed); `nil` enables every button.
    var isActionEnabled: (@MainActor (ContentStateAction) -> Bool)?
    /// The top inset (the Details header).
    var topInset: CGFloat = 0 {
        didSet { if topInset != oldValue { needsLayout = true } }
    }

    nonisolated override var isFlipped: Bool { true }

    /// The text size the state is shown at (its width grows with it).
    private var typography = Typography()

    /// The widest the state is at 100 % (it grows with the text size, A11Y-G083).
    static let maximumWidth: CGFloat = 520

    /// Shows a state (`.items` hides the overlay). The same state at another text size or
    /// contrast is restyled in place, so its focused button keeps the focus (A11Y-G081).
    func show(_ state: BrowserContentState, typography: Typography, palette: Theme.Palette) {
        if state == self.state, let emptyStateView {
            guard emptyStateView.typography != typography || emptyStateView.palette != palette else { return }
            self.typography = typography
            emptyStateView.typography = typography
            emptyStateView.palette = palette
            needsLayout = true
            return
        }
        guard state != self.state || emptyStateView == nil && state != .items else { return }
        self.state = state
        self.typography = typography
        emptyStateView?.removeFromSuperview()
        emptyStateView = nil
        isHidden = state == .items
        guard state != .items else { return }
        let content = state.content
        let actions = state.actions.map { action in
            EmptyStateView.Action(title: action.title(placeholderTitle: state.placeholderButtonTitle), isEnabled: isActionEnabled?(action) ?? true) { [weak self] in
                self?.onAction?(action)
            }
        }
        let view = EmptyStateView(content: EmptyStateView.Content(title: content.title, message: content.message, symbolName: content.symbol,
                                                                  showsProgress: content.showsProgress, actions: actions))
        view.typography = typography
        view.palette = palette
        if content.showsProgress { view.setAccessibilityRole(.busyIndicator) }
        addSubview(view)
        emptyStateView = view
        needsLayout = true
    }

    /// The first button that can be pressed (keyboard focus of problem states, A11Y-G018).
    var firstButton: NSButton? { emptyStateView?.buttons.first { $0.isEnabled } }

    override func layout() {
        super.layout()
        guard let emptyStateView else { return }
        let width = min(bounds.width - 32, (Self.maximumWidth * max(1, CGFloat(typography.scale))).rounded())
        let size = emptyStateView.fittingSize(forWidth: max(0, width))
        let height = min(size.height, bounds.height - topInset)
        let y = state.isTopAligned ? topInset + 24 : max(topInset, (bounds.height - height) / 2)
        emptyStateView.frame = NSRect(x: ((bounds.width - width) / 2).rounded(), y: y.rounded(), width: max(0, width), height: max(0, height))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // Only the buttons take clicks; the rest belongs to the item view below.
        return hit is NSButton || hit.superview is NSButton ? hit : nil
    }
}
