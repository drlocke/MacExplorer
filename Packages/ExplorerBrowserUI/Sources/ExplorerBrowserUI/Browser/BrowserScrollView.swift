import AppKit
import ExplorerCore
import ExplorerDesign
import Foundation

/// The decision of a horizontal swipe (NAV-101): which direction navigates and how far the
/// gesture may go (the slide is clamped where the history ends).
struct SwipeNavigationDecision: Equatable {
    /// Whether the swipe is tracked at all.
    var tracks: Bool
    /// The lower bound of the gesture amount (−1 when Forward is possible, else 0).
    var minimumAmount: CGFloat
    /// The upper bound (1 when Back is possible, else 0).
    var maximumAmount: CGFloat

    /// No tracking.
    static let none = SwipeNavigationDecision(tracks: false, minimumAmount: 0, maximumAmount: 0)

    /// Decides a scroll-wheel event's swipe: only when the system's "Swipe between pages" is on,
    /// at the beginning of a gesture that is more horizontal than vertical, when the content
    /// cannot scroll further in that direction, and when history exists in that direction.
    static func decide(swipeTrackingEnabled: Bool, phaseBegan: Bool, deltaX: CGFloat, deltaY: CGFloat, canScrollLeft: Bool,
                       canScrollRight: Bool, canGoBack: Bool, canGoForward: Bool) -> SwipeNavigationDecision {
        guard swipeTrackingEnabled, phaseBegan, abs(deltaX) > abs(deltaY), deltaX != 0 else { return .none }
        // A positive deltaX (fingers moving right) goes back; the content must be at its left edge.
        if deltaX > 0, canScrollLeft { return .none }
        if deltaX < 0, canScrollRight { return .none }
        if deltaX > 0, !canGoBack { return .none }
        if deltaX < 0, !canGoForward { return .none }
        return SwipeNavigationDecision(tracks: true, minimumAmount: canGoForward ? -1 : 0, maximumAmount: canGoBack ? 1 : 0)
    }

    /// The navigation a completed gesture performs: back for +1, forward for −1.
    static func navigation(forAmount amount: CGFloat) -> HistoryStep? {
        if amount >= 1 { return .back }
        if amount <= -1 { return .forward }
        return nil
    }

    /// A step through the history.
    enum HistoryStep: Equatable {
        case back, forward
    }
}

/// The scroll view of every layout: swipe navigation (NAV-101) and overlay-scroller insets so
/// the last row is never covered (A11Y-G103).
@MainActor
final class BrowserScrollView: NSScrollView {
    /// Whether Back and Forward are possible.
    var historyState: () -> (canGoBack: Bool, canGoForward: Bool) = { (false, false) }
    /// Performs a history step of a completed swipe.
    var onSwipeNavigation: (@MainActor (SwipeNavigationDecision.HistoryStep) -> Void)?
    /// Whether the system's "Swipe between pages" is on.
    var swipeTrackingEnabled: () -> Bool = { NSEvent.isSwipeTrackingFromScrollEventsEnabled }
    /// Whether motion is reduced (no sliding snapshot).
    var reducesMotion: () -> Bool = { false }
    /// Scrolling started or ended (live scrolling of the metadata scheduler and hover).
    var onLiveScroll: (@MainActor (Bool) -> Void)?
    /// The scroller style changed (*Show scroll bars*, a mouse attached or removed).
    var onScrollerStyleChange: (@MainActor () -> Void)?
    private var snapshotView: NSImageView?

    override func scrollWheel(with event: NSEvent) {
        let history = historyState()
        let clip = contentView.bounds
        let document = documentView?.frame ?? .zero
        let decision = SwipeNavigationDecision.decide(
            swipeTrackingEnabled: swipeTrackingEnabled(), phaseBegan: event.phase == .began, deltaX: event.scrollingDeltaX,
            deltaY: event.scrollingDeltaY, canScrollLeft: clip.minX > document.minX + 0.5, canScrollRight: clip.maxX < document.maxX - 0.5,
            canGoBack: history.canGoBack, canGoForward: history.canGoForward
        )
        guard decision.tracks else {
            super.scrollWheel(with: event)
            return
        }
        trackSwipe(event, decision: decision)
    }

    private func trackSwipe(_ event: NSEvent, decision: SwipeNavigationDecision) {
        let slides = !reducesMotion()
        if slides { beginSnapshot() }
        let handler = Self.swipeHandler(for: self, slides: slides)
        event.trackSwipeEvent(options: [.lockDirection, .clampGestureAmount], dampenAmountThresholdMin: decision.minimumAmount,
                              max: decision.maximumAmount, usingHandler: handler)
    }

    /// The swipe handler, built nonisolated (AppKit calls it during event tracking on the main thread).
    private nonisolated static func swipeHandler(for view: BrowserScrollView, slides: Bool) -> (CGFloat, NSEvent.Phase, Bool, UnsafeMutablePointer<ObjCBool>) -> Void {
        return { amount, phase, isComplete, _ in
            MainActor.assumeIsolated {
                if slides { view.updateSnapshot(amount: amount) }
                guard isComplete else { return }
                if slides { view.endSnapshot() }
                if phase == .ended, let step = SwipeNavigationDecision.navigation(forAmount: amount) {
                    view.onSwipeNavigation?(step)
                }
            }
        }
    }

    override func swipe(with event: NSEvent) {
        // Three-finger swipes configured for page navigation navigate at once (NAV-101).
        if event.deltaX > 0, historyState().canGoBack {
            onSwipeNavigation?(.back)
        } else if event.deltaX < 0, historyState().canGoForward {
            onSwipeNavigation?(.forward)
        } else {
            super.swipe(with: event)
        }
    }

    private func beginSnapshot() {
        guard let representation = bitmapImageRepForCachingDisplay(in: bounds) else { return }
        cacheDisplay(in: bounds, to: representation)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(representation)
        let view = NSImageView(frame: bounds)
        view.image = image
        view.imageScaling = .scaleNone
        view.wantsLayer = true
        view.setAccessibilityElement(false)
        addSubview(view, positioned: .above, relativeTo: nil)
        snapshotView = view
    }

    private func updateSnapshot(amount: CGFloat) {
        snapshotView?.frame.origin.x = bounds.width * amount
    }

    private func endSnapshot() {
        snapshotView?.removeFromSuperview()
        snapshotView = nil
    }

    /// The bottom chrome of the last ``applyScrollerInsets(bottomChrome:)`` (`nil` while the
    /// owner does not manage the insets).
    private var scrollerInsetChrome: CGFloat?

    /// AppKit switches the style of every scroll view live when *Show scroll bars* changes (or a
    /// mouse is attached or removed); the insets follow, or an overlay horizontal scroller
    /// covers the last row after a switch from legacy (A11Y-G103).
    override var scrollerStyle: NSScroller.Style {
        didSet {
            guard scrollerStyle != oldValue else { return }
            if let chrome = scrollerInsetChrome { applyScrollerInsets(bottomChrome: chrome) }
            onScrollerStyleChange?()
        }
    }

    /// The width columns may fill without covering the last one with an overlay scroller
    /// (VIEW-025, A11Y-G103); a legacy scroller already takes its room from the clip view.
    var fillableWidth: CGFloat {
        let overlay = scrollerStyle == .overlay ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay) : 0
        return contentView.bounds.width - contentInsets.left - contentInsets.right - overlay
    }

    /// Adds the overlay scroller width to the insets so the last row and column stay visible
    /// (A11Y-G103), now and after every change of the scroller style.
    func applyScrollerInsets(bottomChrome: CGFloat = 0) {
        scrollerInsetChrome = bottomChrome
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
        var insets = contentInsets
        let bottom = (scrollerStyle == .overlay ? scroller : 0) + bottomChrome
        guard insets.bottom != bottom else { return }
        insets.bottom = bottom
        automaticallyAdjustsContentInsets = false
        contentInsets = insets
    }
}
