import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// ⌘A while the navigation pane has focus (after a click on a row such as Desktop) selects the
/// items of the open folder and moves the focus to them, as the Finder does; the single-selection
/// tree would otherwise swallow it.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneSelectAllTests {
    @Test func selectAllInTheTreeSelectsTheFolderItemsAndFocusesThem() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents"])
        fixture.files(["a.txt", "b.txt", "c.txt"])
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        let tab = try #require(window.activeTab)
        let list = FocusRecordingBrowserView()
        tab.browserView = list
        try await eventuallyOnMain("items listed") { tab.contents.counts.visible == 3 }
        #expect(pane.focusTree())

        let menuItem = NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        #expect(pane.outlineView.validateUserInterfaceItem(menuItem), "⌘A is enabled while the tree has focus")
        pane.outlineView.selectAll(nil)

        #expect(Set(tab.selection.selectedItems.map(\.name)) == ["a.txt", "b.txt", "c.txt"])
        #expect(list.focusItemListCount == 1, "the item list takes the focus, so ⌘C copies the files, not the tree's row")
        fixture.log.states[.selectAll] = .disabled
        #expect(!pane.outlineView.validateUserInterfaceItem(menuItem), "the tree follows the Select All command's state")
        withExtendedLifetime(list) {}
    }
}

/// A browser view that counts focus requests.
@MainActor
private final class FocusRecordingBrowserView: BrowserViewControlling {
    private(set) var focusItemListCount = 0
    var visibleItemIDs: [ItemID] = []
    var scrollAnchor: NavigationHistory.ScrollAnchor?

    func focusItemList() { focusItemListCount += 1 }
    func setIconSize(_ size: Double) {}
    func beginRename(of item: ItemID) {}
    func endRename() {}
    func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition) {}
    func sizeColumnsToFit() {}
    func restore(_ state: NavigationHistory.ViewState) {}
    func zoom(_ direction: ZoomDirection) {}
    func showContextMenuForFocusedItem() {}
    func invalidateAppearance(of items: Set<ItemID>) {}
}

/// The first row (Home) keeps a small gap to the pane's top edge at every pane height.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneTopGapTests {
    @Test func theTreeStartsBelowTheTopEdge() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane(at: "Documents", size: NSSize(width: 260, height: 800))
        #expect(pane.view.isFlipped)
        #expect(pane.scrollView.frame.minY == NavigationPaneViewController.topPadding)
        #expect(pane.scrollView.frame.maxY == pane.view.bounds.maxY, "the tree still reaches the bottom edge")
        pane.view.setFrameSize(NSSize(width: 260, height: 500))
        #expect(pane.scrollView.frame.minY == NavigationPaneViewController.topPadding, "the gap stays when the pane resizes")
        #expect(pane.scrollView.frame.maxY == 500)
    }
}

/// The end of a drag over the pane reaches the pane without calling an AppKit implementation that
/// does not exist (macOS 27 implements `draggingEnded:` on no view class; the unconditional super
/// call ended the app with "unrecognized selector").
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneDragEndTests {
    @Test func theEndOfADragOverThePaneDoesNotCrash() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, pane) = try await fixture.navigationPane(at: "Documents")
        let file = URL(filePath: fixture.home + "/Documents/a.txt")
        let info = FakeDraggingInfo.files([file], pasteboard: fixture.testPasteboard.pasteboard)
        pane.outlineView.draggingExited(info)
        pane.outlineView.draggingEnded(info)
        #expect(!pane.isDragging)
    }
}
