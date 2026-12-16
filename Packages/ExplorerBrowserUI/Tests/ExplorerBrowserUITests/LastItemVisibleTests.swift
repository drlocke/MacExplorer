import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G103: moving the keyboard focus to the last item (End) shows it completely: inside the
/// visible area minus the header and the scroll bars, with scroll bars shown always (legacy)
/// and automatically (overlay), in every layout; info tips near the bottom of the screen open
/// above their item.
@Suite(.limitedConcurrency, .timeLimit(.minutes(3)))
@MainActor
struct LastItemVisibleTests {
    /// The part of the clip view that shows content, in the item view's coordinates: the header
    /// and the bottom insets removed, and the overlay scrollers' width on their edge.
    private func usableRect(of layout: any BrowserLayout) -> NSRect {
        let scroll = layout.scrollView
        let clip = scroll.contentView
        var rect = layout.surface.itemView.convert(clip.bounds, from: clip)
        let insets = clip.contentInsets
        rect.origin.y += insets.top
        rect.size.height -= insets.top + insets.bottom
        if scroll.scrollerStyle == .overlay {
            let width = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .overlay)
            if scroll.hasVerticalScroller { rect.size.width -= width }
            if scroll.hasHorizontalScroller, insets.bottom < width { rect.size.height -= width - insets.bottom }
        }
        return rect
    }

    private func expectLastItemVisible(_ fixture: BrowserFixture, layout name: String, style: NSScroller.Style, rowsOnly: Bool) async throws {
        let controller = try #require(fixture.controller)
        let layout = try #require(controller.activeLayout)
        // A live switch from the other style, whatever the Mac's *Show scroll bars* created the
        // scroll view with (AppKit switches every scroll view when the setting changes).
        layout.scrollView.scrollerStyle = style == .legacy ? .overlay : .legacy
        layout.scrollView.tile()
        layout.scrollView.scrollerStyle = style
        layout.scrollView.tile()
        fixture.hostWindow?.makeFirstResponder(layout.initialFirstResponder)
        fixture.tab.selection.select(fixture.rowID("item-001.txt"))
        layout.surface.itemView.keyDown(with: fixture.key(GridKey.end.0, GridKey.end.1, modifiers: .function))
        await fixture.settle()
        layout.surface.itemView.layoutSubtreeIfNeeded()
        let last = fixture.rowID("item-120.txt")
        #expect(fixture.tab.selection.focusedID == last, "\(name)")
        let frame = try #require(layout.surface.frame(of: .item(last)), "\(name)")
        let usable = usableRect(of: layout)
        let context = "\(name), \(style == .legacy ? "always" : "automatic"): item \(frame), visible \(usable)"
        #expect(frame.minY >= usable.minY - 0.5 && frame.maxY <= usable.maxY + 0.5, "\(context)")
        if !rowsOnly { #expect(frame.minX >= usable.minX - 0.5 && frame.maxX <= usable.maxX + 0.5, "\(context)") }
    }

    @Test(arguments: [NSScroller.Style.legacy, .overlay])
    func theLastItemIsFullyVisibleInEveryLayout(style: NSScroller.Style) async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...120).map { String(format: "item-%03d.txt", $0) }, in: "Documents")
        try await fixture.open("Documents", size: NSSize(width: 700, height: 360))
        try await expectLastItemVisible(fixture, layout: "details", style: style, rowsOnly: true)
        for (layout, rowsOnly) in [(ViewLayout.largeIcons, false), (.smallIcons, false), (.list, false), (.tiles, false), (.content, true)] {
            try await fixture.switchLayout(layout)
            try await expectLastItemVisible(fixture, layout: "\(layout)", style: style, rowsOnly: rowsOnly)
        }
    }

    @Test func infoTipsNearTheBottomOfTheScreenOpenAboveTheItem() throws {
        let screen = try #require(NSScreen.main)
        let visible = screen.visibleFrame
        let panel = InfoTipPanel(environment: BrowserEnvironment())
        // An item row 10 pt above the bottom of the visible screen.
        let low = NSRect(x: visible.midX, y: visible.minY + 10, width: 120, height: 20)
        panel.show(text: "Type: Text Document\nSize: 1.23 KB\nDate modified: 25.09.2026", below: low, typography: Typography())
        #expect(panel.frame.minY >= low.maxY)
        #expect(visible.contains(panel.frame))
        // Higher up it opens below.
        let high = NSRect(x: visible.midX, y: visible.midY, width: 120, height: 20)
        panel.show(text: "Type: Text Document", below: high, typography: Typography())
        #expect(panel.frame.maxY <= high.minY)
        panel.orderOut(nil)
    }
}
