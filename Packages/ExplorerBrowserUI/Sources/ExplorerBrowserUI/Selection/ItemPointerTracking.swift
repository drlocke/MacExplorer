import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The mouse tracking every item view shares (VIEW-180 … VIEW-183, OPS-034, OPS-025, OPS-037):
/// after a mouse-down the ``SelectionController`` decides whether a drag of the selection or a
/// rubber band may start; this helper runs AppKit's tracking loop until the pointer crossed the
/// 4-pt drag threshold (then the drag or the band starts) or the button was released (then the
/// click completes). The band autoscrolls on a periodic timer while the pointer is near an edge.
@MainActor
enum ItemPointerTracking {
    /// Handles a primary mouse-down in an item view: ⌃-click opens the context menu (A11Y-G113),
    /// everything else goes through the selection controller's plan.
    static func mouseDown(_ event: NSEvent, in view: NSView, surface: any ItemSurface, context: BrowserContext,
                          beginDrag: (NSEvent, ItemID, Bool) -> Void) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let point = view.convert(event.locationInWindow, from: nil)
        view.window?.makeFirstResponder(view)
        if flags.contains(.control) {
            context.menus.presentMenu(for: event, hit: surface.hit(at: point))
            return
        }
        context.typeSelect.reset()
        let hit = surface.hit(at: point)
        let plan = context.selection.mouseDown(hit: hit, modifiers: event.modifierFlags, clickCount: event.clickCount, timestamp: event.timestamp)
        switch plan {
        case .none:
            return
        case .dragCandidate(let id):
            trackDragCandidate(event, in: view, itemID: id, hit: hit, isSecondary: false, context: context, beginDrag: beginDrag)
        case .rubberBandCandidate:
            trackRubberBandCandidate(event, in: view, hit: hit, surface: surface, context: context)
        }
    }

    /// A secondary mouse-down: on an item's icon or name a right-button drag may start (the drop
    /// menu asks, OPS-025); a release without a drag opens the context menu.
    static func rightMouseDown(_ event: NSEvent, in view: NSView, surface: any ItemSurface, context: BrowserContext,
                               beginDrag: (NSEvent, ItemID, Bool) -> Void) {
        view.window?.makeFirstResponder(view)
        let hit = surface.hit(at: view.convert(event.locationInWindow, from: nil))
        if case .item(let id, let part) = hit, part == .icon || part == .name {
            if !context.tab.selection.isSelected(id) { context.tab.selection.select(id) }
            trackDragCandidate(event, in: view, itemID: id, hit: hit, isSecondary: true, context: context, beginDrag: beginDrag)
            return
        }
        context.menus.presentMenu(for: event, hit: hit)
    }

    /// Waits for the drag threshold: a drag of the selection starts, or the release completes
    /// the click (or opens the menu of a secondary click).
    static func trackDragCandidate(_ down: NSEvent, in view: NSView, itemID: ItemID, hit: ItemHit, isSecondary: Bool, context: BrowserContext,
                                   beginDrag: (NSEvent, ItemID, Bool) -> Void) {
        guard let window = view.window else { return }
        let start = down.locationInWindow
        let dragged: NSEvent.EventTypeMask = isSecondary ? .rightMouseDragged : .leftMouseDragged
        let released: NSEvent.EventTypeMask = isSecondary ? .rightMouseUp : .leftMouseUp
        while let event = window.nextEvent(matching: [dragged, released]) {
            if event.type == .leftMouseUp || event.type == .rightMouseUp {
                if isSecondary {
                    context.menus.presentMenu(for: down, hit: hit)
                } else {
                    context.selection.mouseUp(hit: hit, modifiers: down.modifierFlags, clickCount: down.clickCount, timestamp: down.timestamp)
                }
                return
            }
            if InteractionTiming.exceedsDragThreshold(from: start, to: event.locationInWindow) {
                beginDrag(event, itemID, isSecondary)
                return
            }
        }
    }

    /// Waits for the drag threshold, then runs a rubber band (VIEW-183) until the release; the
    /// view autoscrolls while the pointer is near or beyond an edge.
    static func trackRubberBandCandidate(_ down: NSEvent, in view: NSView, hit: ItemHit, surface: any ItemSurface, context: BrowserContext) {
        guard let window = view.window else { return }
        let start = down.locationInWindow
        var band: RubberBandController?
        NSEvent.startPeriodicEvents(afterDelay: 0.1, withPeriod: 0.05)
        defer { NSEvent.stopPeriodicEvents() }
        var lastDrag = down
        while let event = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .periodic]) {
            switch event.type {
            case .leftMouseUp:
                if let band {
                    band.end()
                } else {
                    context.selection.mouseUp(hit: hit, modifiers: down.modifierFlags, clickCount: down.clickCount, timestamp: down.timestamp)
                }
                return
            case .periodic:
                guard let band else { continue }
                if view.autoscroll(with: lastDrag) { band.update(to: view.convert(lastDrag.locationInWindow, from: nil)) }
            default:
                lastDrag = event
                if band == nil, InteractionTiming.exceedsDragThreshold(from: start, to: event.locationInWindow) {
                    context.selection.dragDidStart()
                    let created = RubberBandController(surface: surface, selection: context.tab.selection, hostView: view)
                    created.begin(at: view.convert(start, from: nil), modifiers: down.modifierFlags)
                    band = created
                }
                band?.update(to: view.convert(event.locationInWindow, from: nil))
            }
        }
    }

    /// The items a drag that starts on `anchor` carries: the normalized selection when the
    /// anchor is selected, else the anchor alone.
    /// Virtual items (hosts, unmounted mappings, libraries, tags, cameras) have no file to
    /// drag and are left out.
    static func draggedItems(anchor: ItemID, context: BrowserContext) -> [FileItem] {
        let items = context.tab.selection.isSelected(anchor) ? context.tab.selection.normalizedItems : context.item(withID: anchor).map { [$0] } ?? []
        return items.filter { !VirtualItems.isVirtual($0) }
    }
}

/// Autoscrolling while a drag hovers near the edge of an item view (OPS-037): within
/// ``edgeWidth`` of an edge the view scrolls by up to ``maximumStep`` per update, faster the
/// closer the pointer is to the edge.
nonisolated enum DragAutoscroll {
    /// The sensitive band along each edge.
    static let edgeWidth: CGFloat = 24
    /// The largest scroll step per dragging update.
    static let maximumStep: CGFloat = 20

    /// The scroll delta for a pointer at `point` in a visible rectangle (flipped coordinates):
    /// negative y scrolls up, positive down; x likewise for horizontal layouts.
    static func delta(for point: CGPoint, in visible: CGRect, horizontal: Bool) -> CGVector {
        func step(_ distance: CGFloat) -> CGFloat {
            guard distance < edgeWidth else { return 0 }
            let closeness = 1 - max(0, distance) / edgeWidth
            return max(1, (closeness * maximumStep).rounded())
        }
        if horizontal {
            let left = point.x - visible.minX, right = visible.maxX - point.x
            if left < edgeWidth { return CGVector(dx: -step(left), dy: 0) }
            if right < edgeWidth { return CGVector(dx: step(right), dy: 0) }
            return .zero
        }
        let top = point.y - visible.minY, bottom = visible.maxY - point.y
        if top < edgeWidth { return CGVector(dx: 0, dy: -step(top)) }
        if bottom < edgeWidth { return CGVector(dx: 0, dy: step(bottom)) }
        return .zero
    }
}
