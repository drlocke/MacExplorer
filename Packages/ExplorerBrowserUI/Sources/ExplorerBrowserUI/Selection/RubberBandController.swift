import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import QuartzCore

/// Rubber-band (marquee) selection (VIEW-183): a translucent accent rectangle from the drag
/// start that selects the intersecting items live. A plain drag replaces the selection, ⌘-drag
/// toggles the intersected items relative to the selection at the start, ⇧-drag adds them. The
/// item view autoscrolls near its edges while the band follows the pointer.
///
/// `NSTableView` has no marquee (it drag-selects contiguous rows) and the collection layouts keep
/// AppKit's selection off, so every layout uses this controller through its ``ItemSurface``.
@MainActor
final class RubberBandController {
    /// How the band combines with the selection that existed when it started.
    enum Mode: Equatable {
        case replace, toggle, add
    }

    private unowned let surface: any ItemSurface
    private let selection: SelectionModel
    private weak var hostView: NSView?
    private let layer = CAShapeLayer()
    private var start = NSPoint.zero
    private var initialSelection: Set<ItemID> = []
    private(set) var mode = Mode.replace
    /// The current band rectangle in the host view's coordinates.
    private(set) var rect = NSRect.zero

    init(surface: any ItemSurface, selection: SelectionModel, hostView: NSView) {
        self.surface = surface
        self.selection = selection
        self.hostView = hostView
    }

    /// The mode of the modifier keys.
    static func mode(for flags: NSEvent.ModifierFlags) -> Mode {
        let modifiers = flags.intersection(.deviceIndependentFlagsMask)
        if modifiers.contains(.command) { return .toggle }
        if modifiers.contains(.shift) { return .add }
        return .replace
    }

    /// Starts the band at `point` (host view coordinates).
    func begin(at point: NSPoint, modifiers: NSEvent.ModifierFlags) {
        start = point
        mode = Self.mode(for: modifiers)
        initialSelection = selection.selectedIDs
        rect = NSRect(origin: point, size: .zero)
        guard let hostView else { return }
        hostView.wantsLayer = true
        layer.fillColor = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.2).cgColor
        layer.strokeColor = NSColor.selectedContentBackgroundColor.cgColor
        layer.lineWidth = 1
        layer.zPosition = 1000
        hostView.layer?.addSublayer(layer)
    }

    /// Extends the band to `point` and selects the intersected items.
    func update(to point: NSPoint) {
        rect = NSRect(x: min(start.x, point.x), y: min(start.y, point.y), width: abs(point.x - start.x), height: abs(point.y - start.y))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.path = CGPath(rect: rect.insetBy(dx: 0.5, dy: 0.5), transform: nil)
        CATransaction.commit()
        let hit = Set(surface.items(intersecting: rect))
        let selected: Set<ItemID> = switch mode {
        case .replace: hit
        case .add: initialSelection.union(hit)
        case .toggle: initialSelection.symmetricDifference(hit)
        }
        guard selected != selection.selectedIDs else { return }
        let focus = surface.items(intersecting: rect).last
        selection.setSelection(selected, focus: focus, cause: .rubberBand)
    }

    /// Ends the band.
    func end() {
        layer.removeFromSuperlayer()
        surface.selectionDidChange()
    }
}
