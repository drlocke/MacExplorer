import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-001, NAV-091, NAV-101, VIEWS-G283: hosting, the contract, keys and swipes.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct BrowserViewControllerTests {
    @Test func theControllerShowsTheFolderInDetailsAndBecomesTheTabsBrowserView() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["b.txt", "a.txt", "c.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        #expect(controller.layoutFamily == .details)
        #expect(fixture.tab.browserView === controller)
        #expect(fixture.rowNames == ["a.txt", "b.txt", "c.txt"])
        #expect(fixture.outline.tableColumns.first?.identifier.rawValue == PropertyKey.name.rawValue)
        #expect(fixture.outline.outlineTableColumn?.identifier.rawValue == PropertyKey.name.rawValue)
        #expect(controller.contentState.showsItems)
    }

    @Test func everyLayoutFamilyHasItsRegisteredLayout() {
        for layout in ViewLayout.allCases {
            #expect(BrowserViewController.family(for: layout) == BrowserLayoutFamily(layout))
            #expect(BrowserViewController.layoutFactories[BrowserLayoutFamily(layout)] != nil)
        }
        #expect(BrowserLayoutFamily(.extraLargeIcons) == .icons)
        #expect(BrowserLayoutFamily(.smallIcons) == .icons)
        #expect(BrowserLayoutFamily(.largeIcons) == .icons)
        #expect(BrowserLayoutFamily(.list) == .list)
        #expect(BrowserLayoutFamily(.tiles) == .tiles)
        #expect(BrowserLayoutFamily(.content) == .content)
    }

    @Test func switchingTheLayoutKeepsTheSelectionAndReloadsNothing() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt", "d.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.tab.selection.setSelection([fixture.rowID("b.txt"), fixture.rowID("c.txt"), fixture.rowID("d.txt")])
        await fixture.settle()
        let listings = fixture.fileSystem.listedFolderPaths.count
        fixture.tab.updateView { $0.setLayout(.largeIcons) }
        await fixture.settle()
        fixture.tab.updateView { $0.setLayout(.details) }
        await fixture.settle()
        #expect(Set(fixture.selectedNames) == ["b.txt", "c.txt", "d.txt"])
        #expect(fixture.fileSystem.listedFolderPaths.count == listings)
        #expect(fixture.outline.selectedRowIndexes.count == 3)
    }

    @Test func backspaceGoesBackAndNeverTrashes() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let recorder = fixture.record([.goBack, .fileMoveToTrash])
        fixture.focusList()
        fixture.tab.selection.select(fixture.rowID("a.txt"))
        fixture.press(0x33, "\u{7F}")
        try await eventuallyOnMain { recorder.commands == [.goBack] }
        #expect(!recorder.commands.contains(.fileMoveToTrash))
    }

    @Test func forwardDeleteAndCommandDeleteMoveToTheTrash() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        let recorder = fixture.record([.fileMoveToTrash])
        fixture.tab.selection.select(fixture.rowID("a.txt"))
        fixture.press(0x75, "\u{F728}", modifiers: .function)
        try await eventuallyOnMain { recorder.commands == [.fileMoveToTrash] }
        #expect(recorder.performed.first?.1.items.map(\.name) == ["a.txt"])
    }

    @Test func swipesNavigateOnlyWhereHistoryExistsAndTheContentIsAtItsEdge() {
        let back = SwipeNavigationDecision.decide(swipeTrackingEnabled: true, phaseBegan: true, deltaX: 12, deltaY: 1, canScrollLeft: false,
                                                  canScrollRight: false, canGoBack: true, canGoForward: false)
        #expect(back.tracks)
        #expect(back.minimumAmount == 0)
        #expect(back.maximumAmount == 1)
        #expect(!SwipeNavigationDecision.decide(swipeTrackingEnabled: true, phaseBegan: true, deltaX: 12, deltaY: 1, canScrollLeft: false,
                                                canScrollRight: false, canGoBack: false, canGoForward: true).tracks)
        #expect(!SwipeNavigationDecision.decide(swipeTrackingEnabled: false, phaseBegan: true, deltaX: 12, deltaY: 1, canScrollLeft: false,
                                                canScrollRight: false, canGoBack: true, canGoForward: true).tracks)
        #expect(!SwipeNavigationDecision.decide(swipeTrackingEnabled: true, phaseBegan: true, deltaX: 3, deltaY: 9, canScrollLeft: false,
                                                canScrollRight: false, canGoBack: true, canGoForward: true).tracks)
        #expect(!SwipeNavigationDecision.decide(swipeTrackingEnabled: true, phaseBegan: true, deltaX: 12, deltaY: 1, canScrollLeft: true,
                                                canScrollRight: false, canGoBack: true, canGoForward: true).tracks)
        #expect(!SwipeNavigationDecision.decide(swipeTrackingEnabled: true, phaseBegan: false, deltaX: 12, deltaY: 1, canScrollLeft: false,
                                                canScrollRight: false, canGoBack: true, canGoForward: true).tracks)
        let forward = SwipeNavigationDecision.decide(swipeTrackingEnabled: true, phaseBegan: true, deltaX: -12, deltaY: 1, canScrollLeft: false,
                                                     canScrollRight: false, canGoBack: true, canGoForward: true)
        #expect(forward.tracks && forward.minimumAmount == -1 && forward.maximumAmount == 1)
        #expect(SwipeNavigationDecision.navigation(forAmount: 1) == .back)
        #expect(SwipeNavigationDecision.navigation(forAmount: -1) == .forward)
        #expect(SwipeNavigationDecision.navigation(forAmount: 0.6) == nil)
    }

    @Test func revealSelectsAndScrollsAndTheAnchorRoundTrips() async throws {
        let fixture = try await BrowserFixture.make()
        let names = (0..<200).map { String(format: "file-%03d.txt", $0) }
        fixture.files(names, in: "Documents")
        let controller = try await fixture.open("Documents", size: NSSize(width: 700, height: 300))
        controller.reveal([fixture.rowID("file-150.txt")], selects: true, position: .minimal)
        await fixture.settle()
        #expect(fixture.selectedNames == ["file-150.txt"])
        #expect(controller.visibleItemIDs.contains(fixture.rowID("file-150.txt")))
        let anchor = try #require(controller.scrollAnchor)
        controller.reveal([fixture.rowID("file-000.txt")], selects: false, position: .top)
        await fixture.settle()
        #expect(controller.visibleItemIDs.first == fixture.rowID("file-000.txt"))
        controller.restore(NavigationHistory.ViewState(selection: [fixture.rowID("file-150.txt")], scrollAnchor: anchor))
        await fixture.settle()
        #expect(controller.scrollAnchor?.itemID == anchor.itemID)
    }

    @Test func switchingFromAnIconLayoutToDetailsKeepsTheFirstRowBelowTheHeader() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((0..<30).map { String(format: "file-%02d.txt", $0) }, in: "Documents")
        let controller = try await fixture.open("Documents", size: NSSize(width: 700, height: 400))
        for layout in [ViewLayout.mediumIcons, .tiles, .content, .list, .extraLargeIcons] {
            fixture.tab.updateView { $0.setLayout(layout) }
            await fixture.settle()
            #expect(controller.layoutFamily == BrowserLayoutFamily(layout))
            // The other way round: the icon layout starts at its origin, with its inset.
            let gridClip = try #require(fixture.grid?.collectionView.enclosingScrollView?.contentView)
            #expect(gridClip.bounds.origin == .zero, "\(layout) after Details")
            fixture.tab.updateView { $0.setLayout(.details) }
            await fixture.settle()
            let details = try #require(fixture.details)
            let clip = details.scrollView.contentView
            let header = details.headerView.frame.height
            // The first row starts right below the header, not under it (the grid's anchor
            // carries its top margin).
            #expect(abs(clip.bounds.minY + header) < 0.5, "after \(layout)")
            #expect(controller.visibleItemIDs.first == fixture.rowID("file-00.txt"))
            #expect(controller.scrollAnchor?.itemID == fixture.rowID("file-00.txt"))
            #expect(abs((controller.scrollAnchor?.offset ?? -1)) < 0.5)
        }
    }

    @Test func theDetailsScrollAnchorRestoresTheSameOffsetBelowTheHeader() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files((0..<200).map { String(format: "file-%03d.txt", $0) }, in: "Documents")
        let controller = try await fixture.open("Documents", size: NSSize(width: 700, height: 300))
        let details = try #require(fixture.details)
        let clip = details.scrollView.contentView
        // At the top: row 0, no offset.
        #expect(controller.scrollAnchor?.itemID == fixture.rowID("file-000.txt"))
        #expect(abs(controller.scrollAnchor?.offset ?? -1) < 0.5)
        // Half a row scrolled: the partly hidden row is the anchor, with a negative offset.
        clip.scroll(to: NSPoint(x: 0, y: clip.bounds.minY + 24 * 40 + 10))
        details.scrollView.reflectScrolledClipView(clip)
        let anchor = try #require(controller.scrollAnchor)
        #expect(anchor.itemID == fixture.rowID("file-040.txt"))
        #expect(abs(anchor.offset + 10) < 0.5)
        controller.reveal([fixture.rowID("file-000.txt")], selects: false, position: .top)
        await fixture.settle()
        controller.restore(NavigationHistory.ViewState(selection: [], scrollAnchor: anchor))
        await fixture.settle()
        #expect(controller.scrollAnchor?.itemID == anchor.itemID)
        #expect(abs((controller.scrollAnchor?.offset ?? 0) - anchor.offset) < 0.5)
        // An anchor below the end is clamped to the last page.
        controller.restore(NavigationHistory.ViewState(selection: [], scrollAnchor: .init(itemID: fixture.rowID("file-199.txt"), offset: 0)))
        await fixture.settle()
        let maximum = details.outlineView.frame.maxY + clip.contentInsets.bottom - clip.bounds.height
        #expect(abs(clip.bounds.minY - maximum) < 0.5)
    }

    @Test func zoomStepsThroughTheLayoutsAndActualSizeRestoresThePreset() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        fixture.tab.updateView { $0.setLayout(.mediumIcons) }
        controller.zoom(.zoomIn)
        #expect(fixture.tab.viewSettings.iconSize == 56)
        controller.zoom(.actualSize)
        #expect(fixture.tab.viewSettings.iconSize == 48)
        fixture.tab.updateView { $0.setLayout(.details) }
        controller.zoom(.zoomOut)
        #expect(fixture.tab.viewSettings.layout == .tiles)
    }

    @Test func theWebSearchURLEncodesTheQuery() {
        let url = BrowserViewController.webSearchURL(template: "https://www.google.com/search?q=%@", query: "invoice 2026")
        #expect(url?.absoluteString == "https://www.google.com/search?q=invoice%202026")
    }
}
