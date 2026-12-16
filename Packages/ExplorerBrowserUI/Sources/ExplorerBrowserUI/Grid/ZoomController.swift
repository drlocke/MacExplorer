import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// Continuous icon zoom by gesture (VIEW-011): ⌘ + scroll wheel and trackpad pinch step through
/// the zoom table (``ViewSettings/zoomSteps``) and, beyond 16 pt, through List, Details, Tiles
/// and Content. A mouse wheel notch is one step; precise (trackpad) deltas and pinches are
/// accumulated so that 10 points of scrolling or 0.1 of magnification make one step. The wheel
/// direction is the physical one (rolling away zooms in, like Windows ⌃-wheel) whatever the
/// "natural scrolling" setting. The item under the pointer keeps its place (the anchor is
/// handed to the browser view controller's zoom). `⌃`-scroll is never used: it is the system's
/// Accessibility Zoom.
@MainActor
final class ZoomController {
    /// Precise scrolling points per zoom step.
    static let preciseDistancePerStep: CGFloat = 10
    /// Magnification per zoom step.
    static let magnificationPerStep: CGFloat = 0.1

    /// Performs one step with its anchor (the browser view controller's zoom).
    var perform: (ZoomDirection, ZoomAnchor) -> Void
    private var scrollAccumulator: CGFloat = 0
    private var magnificationAccumulator: CGFloat = 0
    /// The steps performed (tests and diagnostics).
    private(set) var performedSteps: [ZoomDirection] = []

    /// A controller that performs steps through `perform`.
    init(perform: @escaping (ZoomDirection, ZoomAnchor) -> Void) {
        self.perform = perform
    }

    /// A ⌘-scroll-wheel event at `point` (item-view coordinates).
    func scrollWheel(_ event: NSEvent, at point: NSPoint) {
        if event.phase == .began || event.phase == .mayBegin { scrollAccumulator = 0 }
        let physical = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        let directions = scrollSteps(physicalDelta: physical, isPrecise: event.hasPreciseScrollingDeltas)
        for direction in directions { step(direction, at: point) }
    }

    /// A pinch at `point`.
    func magnify(_ event: NSEvent, at point: NSPoint) {
        if event.phase == .began { magnificationAccumulator = 0 }
        for direction in magnificationSteps(event.magnification) { step(direction, at: point) }
        if event.phase == .ended || event.phase == .cancelled { magnificationAccumulator = 0 }
    }

    /// The steps of a physical scroll delta (positive = the wheel rolled away / fingers moved up).
    func scrollSteps(physicalDelta delta: CGFloat, isPrecise: Bool) -> [ZoomDirection] {
        guard delta != 0 else { return [] }
        guard isPrecise else { return [delta > 0 ? .zoomIn : .zoomOut] }
        scrollAccumulator += delta
        var steps: [ZoomDirection] = []
        while abs(scrollAccumulator) >= Self.preciseDistancePerStep {
            let direction: ZoomDirection = scrollAccumulator > 0 ? .zoomIn : .zoomOut
            steps.append(direction)
            scrollAccumulator -= scrollAccumulator > 0 ? Self.preciseDistancePerStep : -Self.preciseDistancePerStep
        }
        return steps
    }

    /// The steps of a magnification delta (positive = spreading fingers).
    func magnificationSteps(_ magnification: CGFloat) -> [ZoomDirection] {
        guard magnification.isFinite, magnification != 0 else { return [] }
        magnificationAccumulator += magnification
        var steps: [ZoomDirection] = []
        while abs(magnificationAccumulator) >= Self.magnificationPerStep {
            let direction: ZoomDirection = magnificationAccumulator > 0 ? .zoomIn : .zoomOut
            steps.append(direction)
            magnificationAccumulator -= magnificationAccumulator > 0 ? Self.magnificationPerStep : -Self.magnificationPerStep
        }
        return steps
    }

    private func step(_ direction: ZoomDirection, at point: NSPoint) {
        performedSteps.append(direction)
        if performedSteps.count > 64 { performedSteps.removeFirst(performedSteps.count - 64) }
        perform(direction, .point(point))
    }
}
