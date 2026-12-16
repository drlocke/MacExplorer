import Foundation

/// The tab width rules of the tab strip (TAB-025, TAB-024, TAB-007): WinUI `TabView` defaults
/// (minimum 100 pt, maximum 240 pt), equal widths, overflow scrolling and the insertion gap
/// during drags. Pure; `TabStripView` (ExplorerChromeUI) lays out its views from the result.
public enum TabStripMetrics {
    /// The narrowest tab.
    public static let minimumTabWidth: Double = 100
    /// The widest tab.
    public static let maximumTabWidth: Double = 240
    /// The tab height inside the title-bar row.
    public static let tabHeight: Double = 32
    /// The `+` button and the overflow chevrons: 32 × 24 pt.
    public static let buttonWidth: Double = 32
    /// The height of the `+` button and the overflow chevrons.
    public static let buttonHeight: Double = 24
    /// The padding at each end of the strip.
    public static let padding: Double = 4
    /// One chevron click scrolls this far.
    public static let scrollStep: Double = 50
    /// Auto-scroll starts this close to an overflowed edge during a drag.
    public static let autoScrollEdge: Double = 24
    /// Leaving the strip vertically by more than this hands a reorder drag over to tear-out.
    public static let tearOutDistance: Double = 24
    /// A press must move this far before a tab drag starts.
    public static let dragThreshold: Double = 3

    /// The equal width of `count` tabs in `availableWidth`: `min(max(available / n, 100), 240)`.
    ///
    /// - Parameter minimumTabWidth: the narrowest tab; the tab strip passes the minimum scaled
    ///   with the app's text size (A11Y-G083), so a tab keeps room for its title at large text
    ///   sizes. The widest tab is never narrower than it.
    public static func tabWidth(availableWidth: Double, count: Int, minimumTabWidth: Double = TabStripMetrics.minimumTabWidth) -> Double {
        let maximum = max(maximumTabWidth, minimumTabWidth)
        guard count > 0 else { return maximum }
        let share = availableWidth.isFinite ? availableWidth / Double(count) : maximum
        return min(max(share, minimumTabWidth), maximum)
    }

    /// One tab's horizontal slot in the scrollable content.
    public struct Slot: Hashable, Sendable {
        /// The leading edge.
        public var x: Double
        /// The width.
        public var width: Double

        /// The trailing edge.
        public var maxX: Double { x + width }
    }

    /// The layout of the strip.
    public struct Layout: Hashable, Sendable {
        /// Tab slots in content coordinates (x = 0 at the leading edge of the tab area).
        public var tabs: [Slot]
        /// The insertion gap, when a drag reserves one.
        public var gap: Slot?
        /// The width of one tab.
        public var tabWidth: Double
        /// The width of all tabs (and the gap).
        public var contentWidth: Double
        /// The visible width of the tab area.
        public var visibleWidth: Double
        /// Whether the tabs overflow (the chevrons are shown and the area scrolls).
        public var overflows: Bool
        /// The x position of the `+` button in strip coordinates.
        public var addButtonX: Double
    }

    /// Lays out `count` tabs in a strip of `stripWidth` (the width right of the traffic lights).
    ///
    /// - Parameters:
    ///   - reserveGapAt: during a drag over the strip, the index at which exactly one extra tab
    ///     width is reserved (TAB-018, TAB-025).
    ///   - frozenTabWidth: the width kept while the pointer closes tabs in a row (TAB-007).
    ///   - minimumTabWidth: the narrowest tab (scaled with the text size, A11Y-G083); more tabs
    ///     than fit at this width overflow and scroll.
    public static func layout(
        stripWidth: Double,
        count: Int,
        reserveGapAt gapIndex: Int? = nil,
        frozenTabWidth: Double? = nil,
        minimumTabWidth: Double = TabStripMetrics.minimumTabWidth
    ) -> Layout {
        let slots = count + (gapIndex == nil ? 0 : 1)
        let available = max(stripWidth - buttonWidth - 2 * padding, 0)
        let maximum = max(maximumTabWidth, minimumTabWidth)
        var width = frozenTabWidth.map { min(max($0, minimumTabWidth), maximum) }
            ?? tabWidth(availableWidth: available, count: slots, minimumTabWidth: minimumTabWidth)
        var overflows = Double(slots) * width > available + 0.001
        var visible = available
        if overflows {
            visible = max(available - 2 * buttonWidth, 0)
            if frozenTabWidth == nil { width = tabWidth(availableWidth: visible, count: slots, minimumTabWidth: minimumTabWidth) }
            overflows = Double(slots) * width > visible + 0.001
            if !overflows { visible = available }
        }
        var tabs: [Slot] = []
        var gap: Slot?
        var x = 0.0
        let clampedGap = gapIndex.map { min(max($0, 0), count) }
        for index in 0...max(count, 0) {
            if index == clampedGap {
                gap = Slot(x: x, width: width)
                x += width
            }
            guard index < count else { break }
            tabs.append(Slot(x: x, width: width))
            x += width
        }
        let contentWidth = x
        let leading = padding + (overflows ? buttonWidth : 0)
        let addButtonX = overflows ? leading + visible + buttonWidth : leading + min(contentWidth, visible)
        return Layout(tabs: tabs, gap: gap, tabWidth: width, contentWidth: contentWidth, visibleWidth: visible, overflows: overflows, addButtonX: addButtonX)
    }

    /// The scroll offset that shows the tab at `index` fully (TAB-024: the active tab is always
    /// scrolled into view), starting from `currentOffset`.
    public static func scrollOffset(toReveal index: Int, in layout: Layout, currentOffset: Double) -> Double {
        guard layout.overflows, layout.tabs.indices.contains(index) else { return 0 }
        let slot = layout.tabs[index]
        let maximum = max(layout.contentWidth - layout.visibleWidth, 0)
        var offset = min(max(currentOffset, 0), maximum)
        if slot.x < offset { offset = slot.x }
        if slot.maxX > offset + layout.visibleWidth { offset = slot.maxX - layout.visibleWidth }
        return min(max(offset, 0), maximum)
    }

    /// The index at which a dragged tab lands for a pointer at content x `position` (the gap
    /// follows the pointer's slot).
    public static func insertionIndex(forContentX position: Double, count: Int, tabWidth: Double) -> Int {
        guard tabWidth > 0 else { return count }
        return min(max(Int((position / tabWidth).rounded(.down)), 0), count)
    }
}
