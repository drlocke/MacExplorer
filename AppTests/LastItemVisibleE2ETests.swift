import AppKit
import ExplorerBrowserUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Overlay scrollers never cover the last row or column (A11Y-G103, A11Y-G136): in every
    /// layout, after the keyboard focus moved to the last item (End), the item's frame lies fully
    /// inside the part of the item list that no scroller, header, bar or chrome covers, with the
    /// scroll bars shown always (legacy scrollers) and automatically (overlay scrollers).
    @Suite(.timeLimit(.minutes(5))) struct LastItemVisibleE2ETests {
        /// The part of a scroll view's clip view (screen coordinates) that shows content: without
        /// the content insets (the Details header, bars) and without visible scrollers.
        static func uncoveredRect(of scroll: NSScrollView) -> NSRect {
            let clip = scroll.contentView
            var rect = clip.bounds
            let insets = clip.contentInsets
            rect.origin.y += clip.isFlipped ? insets.top : insets.bottom
            rect.size.height -= insets.top + insets.bottom
            rect.origin.x += insets.left
            rect.size.width -= insets.left + insets.right
            var visible = clip.convert(rect, to: nil)
            // Overlay scrollers cover the end of the scrolling axis: the horizontal one the last
            // row, the vertical one the last column of a horizontally scrolling layout (List).
            let scrollsHorizontally = (scroll.documentView?.frame.width ?? 0) > clip.bounds.width + 1
            let covering = [scroll.horizontalScroller, scrollsHorizontally ? scroll.verticalScroller : nil].compactMap { $0 }
            for scroller in covering where !scroller.isHidden && scroller.alphaValue > 0 && scroller.superview != nil && scroll.scrollerStyle == .overlay {
                let frame = scroller.convert(scroller.bounds, to: nil)
                guard frame.intersects(visible) else { continue }
                if scroller === scroll.verticalScroller {
                    visible.size.width = max(0, frame.minX - visible.minX)
                } else {
                    let top = frame.maxY
                    visible.size.height = max(0, visible.maxY - top)
                    visible.origin.y = top
                }
            }
            return scroll.window?.convertToScreen(visible) ?? visible
        }

        static let end = String(UnicodeScalar(UInt16(NSEndFunctionKey)).map(Character.init) ?? " ")
        static let home = String(UnicodeScalar(UInt16(NSHomeFunctionKey)).map(Character.init) ?? " ")

        @Test(arguments: [ViewLayout.details, .list, .tiles, .content, .smallIcons, .mediumIcons, .largeIcons, .extraLargeIcons])
        func theLastItemIsFullyVisibleAfterEnd(layout: ViewLayout) async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = fixture.home.appending(components: "Documents", "Many", directoryHint: .isDirectory)
            try await ManyFiles.create(400, in: folder)
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(10), "every item is listed") { tab.contents.snapshot.count == 400 }
            try await ScrollPerformanceE2ETests.show(tab, as: layout)
            let browser = try #require(tab.browserView as? BrowserViewController)
            let scroll = try ScrollPerformanceE2ETests.scrollView(of: tab)
            let last = ItemID(url: folder.appending(component: ManyFiles.name(399)))
            for style in [NSScroller.Style.legacy, .overlay] {
                scroll.scrollerStyle = style
                scroll.tile()
                try await fixture.focusItemList(of: tab)
                try fixture.pressInWindow(Self.home, keyCode: 115, in: window)
                await settle(100)
                try fixture.pressInWindow(Self.end, keyCode: 119, in: window)
                try await eventuallyOnMain(timeout: .seconds(5), "\(layout.rawValue): End focuses the last item") { tab.selection.focusedID == last }
                await PerformanceBudget.quiesce(300)
                scroll.window?.displayIfNeeded()
                let element = try #require(browser.accessibilityElement(for: last), "\(layout.rawValue): the last item has an element")
                let frame = element.accessibilityFrame()
                let uncovered = Self.uncoveredRect(of: scroll)
                #expect(uncovered.insetBy(dx: -0.5, dy: -0.5).contains(frame),
                        "\(layout.rawValue), \(style == .legacy ? "scroll bars always" : "overlay scroll bars"): the last item \(frame) lies inside \(uncovered)")
            }
        }
    }
}
