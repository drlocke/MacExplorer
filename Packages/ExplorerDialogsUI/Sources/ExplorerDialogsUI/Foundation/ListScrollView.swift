import AppKit

/// The scroll view of a dialog list whose columns are sized in code (A11Y-G083).
///
/// With System Settings ▸ Appearance ▸ *Show scroll bars* set to "Always" (or "Automatically"
/// with a mouse attached) the vertical scroller is a legacy scroller that takes its width from
/// the rows; with overlay scrollers only the border does. `contentChrome` is the width the rows
/// lose to both at the current style, so a list can widen enough for its columns' minimum
/// widths. AppKit switches the style of every scroll view live when the preference changes;
/// `onScrollerStyleChange` then lets the owner fit its columns again.
final class ListScrollView: NSScrollView {
    /// Called after the scroller style changed.
    var onScrollerStyleChange: (() -> Void)?

    override var scrollerStyle: NSScroller.Style {
        didSet {
            guard scrollerStyle != oldValue else { return }
            onScrollerStyleChange?()
        }
    }

    /// The width the border and a legacy vertical scroller take from the rows.
    var contentChrome: CGFloat {
        let content = NSSize(width: 100, height: 100)
        let frame = NSScrollView.frameSize(forContentSize: content,
                                           horizontalScrollerClass: nil,
                                           verticalScrollerClass: hasVerticalScroller ? NSScroller.self : nil,
                                           borderType: borderType,
                                           controlSize: verticalScroller?.controlSize ?? .regular,
                                           scrollerStyle: scrollerStyle)
        return max(0, frame.width - content.width)
    }
}
