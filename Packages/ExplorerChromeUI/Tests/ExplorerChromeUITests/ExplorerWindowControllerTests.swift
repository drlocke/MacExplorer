import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The window chrome (TAB-001, TAB-048, TAB-053 … TAB-055, NAV-092, NAV-100, NAV-110 … NAV-113,
/// D-67, A11Y-G009) and the `ChromeControlling` contract.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct ExplorerWindowControllerTests {
    private func controller(_ fixture: ChromeFixture, at path: String = "Documents", tabs: [String] = []) async throws -> (WindowModel, ExplorerWindowController) {
        fixture.folders([path] + tabs)
        let window = try await fixture.openWindow(at: path, tabs: tabs)
        let controller = fixture.makeController(window)
        controller.layoutChrome()
        return (window, controller)
    }

    // MARK: Window (TAB-001)

    @Test func windowUsesAFullSizeContentViewWithoutAppKitTabs() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        let nsWindow = try #require(controller.window)
        #expect(nsWindow.styleMask.contains(.fullSizeContentView))
        #expect(nsWindow.titlebarAppearsTransparent)
        #expect(nsWindow.titleVisibility == .hidden)
        #expect(nsWindow.titlebarSeparatorStyle == .none)
        #expect(nsWindow.tabbingMode == .disallowed)
        #expect(!NSWindow.allowsAutomaticWindowTabbing)
        #expect(nsWindow.collectionBehavior.contains(.fullScreenPrimary))
        // A primary window (TABS-G8): it opens on the active Space and takes part in Stage Manager.
        #expect(nsWindow.collectionBehavior.contains(.primary))
        #expect(nsWindow.toolbarStyle == .unifiedCompact)
        #expect(nsWindow.toolbar?.allowsUserCustomization == false)
        #expect(window.chrome === controller)
        #expect(ExplorerWindowController.controller(for: window) === controller)
        #expect(controller.windowWillReturnUndoManager(nsWindow) === fixture.app.undo.undoManager)
    }

    @Test func tabStripStartsTwelvePointsRightOfTheZoomButton() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await controller(fixture)
        let extent = try #require(controller.explorerWindow?.trafficLightExtent)
        #expect(controller.tabStrip.leadingInset == extent.upperBound + 12)
        let layout = try #require(controller.layout)
        #expect(layout.titleRow.height >= 38)
        #expect(!controller.tabStrip.isHidden)
        #expect(controller.navigationBar.frame.minY >= layout.titleRow.maxY - 0.5)
    }

    @Test func titleAndRepresentedURLFollowTheActiveTab() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture, at: "Downloads", tabs: ["Pictures"])
        let nsWindow = try #require(controller.window)
        try await eventuallyOnMain { nsWindow.title == "Downloads" }
        #expect(nsWindow.representedURL?.chromePath == fixture.home + "/Downloads")
        #expect(nsWindow.accessibilityTitle() == "Downloads")
        window.select(window.tabs[1])
        try await eventuallyOnMain { nsWindow.title == "Pictures" }
        #expect(!nsWindow.title.contains("MacExplorer"))
        let home = window.openTab(at: .home)
        try await fixture.waitUntilLoaded(home)
        try await eventuallyOnMain { nsWindow.title == home.titleInfo.baseTitle }
        #expect(nsWindow.representedURL == nil)
    }

    @Test func hiddenTabBarMovesTheNavigationBarUp() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.generalTabsAlwaysShowTabBar.name: .bool(false)])
        let (window, controller) = try await controller(fixture)
        #expect(controller.tabStrip.isHidden)
        #expect(controller.navigationBar.isInTitleBarRow)
        #expect(controller.navigationBar.leadingInset == controller.tabStrip.leadingInset || controller.navigationBar.leadingInset > 60)
        window.openTab(at: fixture.location("Documents"))
        try await eventuallyOnMain {
            controller.layoutChrome()
            return !controller.tabStrip.isHidden
        }
        #expect(!controller.navigationBar.isInTitleBarRow)
    }

    // MARK: Focus cycling (NAV-092)

    @Test func f6VisitsTheStripTheAddressBarTheSearchFieldAndTheContent() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        let browser = RecordingBrowserViewController()
        window.activeTab?.browserView = browser
        let nsWindow = try #require(controller.window)
        controller.moveFocus(forward: true)
        #expect(nsWindow.firstResponder is TabView)
        #expect(controller.focusedArea == .tabStrip)
        controller.moveFocus(forward: true)
        #expect(controller.navigationBar.addressBar.isEditing)
        #expect(controller.currentFocusStop == .addressBar)
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop == .searchField)
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop == .commandBar)
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop == .navigationPane)
        controller.moveFocus(forward: true)
        #expect(browser.calls.contains("focusItemList"))
        controller.focus(.tabStrip)
        controller.moveFocus(forward: false)
        #expect(controller.currentFocusStop == .statusBar)
        controller.moveFocus(forward: false)
        #expect(browser.calls.filter { $0 == "focusItemList" }.count == 2)
    }

    @Test func registeredAreasJoinTheCycleAndHiddenOnesAreSkipped() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await controller(fixture)
        let pane = NSButton(title: "Pane", target: nil, action: nil)
        controller.window?.contentView?.addSubview(pane)
        var visible = true
        controller.registerFocusArea(.navigationPane, responder: { pane }, isVisible: { visible })
        controller.focus(stop: .commandBar)
        controller.moveFocus(forward: true)
        #expect(controller.window?.firstResponder === pane)
        visible = false
        controller.focus(stop: .commandBar)
        controller.moveFocus(forward: true)
        #expect(controller.window?.firstResponder !== pane)
    }

    // MARK: Mouse buttons (NAV-100)

    @Test func mouseButtonsFourAndFiveGoBackAndForward() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        fixture.folders(["Next"])
        let tab = try #require(window.activeTab)
        await tab.navigate(to: fixture.location("Next"))
        try await fixture.waitUntilLoaded(tab)
        let back = try #require(Events.otherMouse(.otherMouseUp, button: 3))
        controller.explorerWindow?.sendEvent(back)
        try await eventuallyOnMain { fixture.log.last(.goBack) != nil }
        try await eventuallyOnMain { tab.location.folderURL?.chromePath == fixture.home + "/Documents" }
        try await fixture.waitUntilLoaded(tab)
        let forward = try #require(Events.otherMouse(.otherMouseUp, button: 4))
        controller.explorerWindow?.sendEvent(forward)
        try await eventuallyOnMain { fixture.log.last(.goForward) != nil }
    }

    // MARK: Zoom and full screen (TAB-054, TAB-055)

    @Test func zoomFillsTheVisibleFrame() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await controller(fixture)
        let nsWindow = try #require(controller.window)
        let proposed = NSRect(x: 0, y: 0, width: 10, height: 10)
        let frame = controller.windowWillUseStandardFrame(nsWindow, defaultFrame: proposed)
        if let screen = nsWindow.screen { #expect(frame == screen.visibleFrame) } else { #expect(frame == proposed) }
    }

    @Test func fullScreenKeepsTheChromeByDefaultAndCanAutoHideIt() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await controller(fixture)
        let nsWindow = try #require(controller.explorerWindow)
        let options = controller.window(nsWindow, willUseFullScreenPresentationOptions: [])
        #expect(options.contains(.autoHideToolbar) && options.contains(.fullScreen))
        controller.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification))
        #expect(controller.isFullScreen)
        #expect(nsWindow.toolbar == nil)
        #expect(!controller.isChromeHiddenInFullScreen)
        controller.layoutChrome()
        #expect(controller.tabStrip.leadingInset == ChromeTheme.fullScreenLeadingInset)
        controller.windowWillExitFullScreen(Notification(name: NSWindow.willExitFullScreenNotification))
        controller.windowDidExitFullScreen(Notification(name: NSWindow.didExitFullScreenNotification))
        #expect(nsWindow.toolbar != nil)

        try await fixture.set(false, for: AppSettings.Keys.generalWindowsAlwaysShowToolbarInFullScreen)
        controller.windowWillEnterFullScreen(Notification(name: NSWindow.willEnterFullScreenNotification))
        #expect(controller.isChromeHiddenInFullScreen)
        controller.pointerMoved(toY: 2)
        #expect(!controller.isChromeHiddenInFullScreen)
        controller.pointerMoved(toY: 500)
        #expect(controller.isChromeHiddenInFullScreen)
        controller.focusSearchField(query: nil)
        #expect(!controller.isChromeHiddenInFullScreen)
    }

    // MARK: ChromeControlling

    @Test func contractFocusesTheFieldsAndShowsMenus() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture, tabs: ["Other"])
        controller.focusAddressBar(editing: true, text: "~/Desktop")
        #expect(controller.navigationBar.addressBar.isEditing)
        #expect(controller.navigationBar.addressBar.field.stringValue == "~/Desktop")
        controller.focusSearchField(query: "invoice")
        #expect(controller.navigationBar.search.field.stringValue == "invoice")
        #expect(controller.focusedArea == .navigationBar)
        controller.showTabContextMenu(for: window.tabs[1].id)
        #expect(fixture.popper.lastMenu?.items.isEmpty == false)
        controller.showTabOverflowMenu()
        let list = try #require(controller.lastTabListMenu)
        #expect(list.items.count == 2)
        #expect(list.items.first { $0.state == .on }?.title == window.displayedTitle(of: try #require(window.activeTab)).title)
        controller.showAddressHistory()
        #expect(controller.navigationBar.addressBar.isEditing)
    }

    // MARK: Placement (TAB-053, TABS-G2)

    @Test func newWindowsAreCenteredAndTheirFrameIsRemembered() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        let frame = try #require(controller.window?.frame)
        #expect(frame.size == NSSize(width: WindowPlacer.defaultSize.width, height: WindowPlacer.defaultSize.height))
        #expect(abs(frame.midX - 720) < 1)
        controller.window?.setFrame(NSRect(x: 50, y: 60, width: 900, height: 600), display: false)
        controller.placement.recordNow()
        #expect(window.placements.mostRecent != nil)
        let signature = ConfigSignature(screens: fixture.screens.screens)
        let stored = fixture.app.stores.session.newWindowPlacement(signature: signature, displayUUID: "SCREEN-A")
        #expect(stored?.record.size == WindowPlacer.Size(width: 900, height: 600))
        let restored = controller.placement.placement(isRestored: true, keyWindowFrame: nil, existingFrames: [])
        #expect(restored.frame.cgRect.size == NSSize(width: 900, height: 600))
    }

    /// TABS-G8: with "Displays have separate Spaces" off a restored window saved across both
    /// displays keeps its frame when its title band is on screen across them; with separate
    /// Spaces it is fitted onto one display.
    @Test(arguments: [false, true])
    func aRestoredWindowAcrossDisplaysFollowsTheSpacesSetting(separateSpaces: Bool) async throws {
        let fixture = try await ChromeFixture.make()
        fixture.screens.screens = FakeScreens.sideBySide
        fixture.screens.screensHaveSeparateSpaces = separateSpaces
        let (window, controller) = try await controller(fixture)
        let straddling = WindowPlacer.Rect(x: -760, y: 200, width: 4_400, height: 600)
        let left = try #require(fixture.screens.screens.first)
        let signature = ConfigSignature(screens: fixture.screens.screens)
        window.placements.store(PlacementRecord(frame: straddling, on: left), for: signature, date: fixture.app.scheduler.date)
        let placement = controller.placement.placement(isRestored: true, keyWindowFrame: nil, existingFrames: [])
        if separateSpaces {
            #expect(!placement.keptSavedFrame)
            #expect(placement.frame.width <= 1_440, "fitted onto one display: \(placement.frame)")
        } else {
            #expect(placement.keptSavedFrame, "kept across the displays")
            #expect(placement.frame == straddling)
        }
        // The window's frame constraint follows the same setting for a frame on no display.
        let explorerWindow = try #require(controller.explorerWindow)
        let gone = NSRect(x: 9_000, y: 200, width: 900, height: 600)
        let constrained = explorerWindow.constrainFrameRect(gone, to: nil)
        let minSize = WindowPlacer.Size(width: explorerWindow.minSize.width, height: explorerWindow.minSize.height)
        #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(constrained), screens: fixture.screens.screens, minSize: minSize,
                                                screensHaveSeparateSpaces: separateSpaces))
    }

    /// VIEWS-G221: a hidden spare window never pushes a new window down the cascade.
    @Test func aSpareWindowIsNoCascadeOrigin() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents"])
        let spare = await fixture.app.makeSpareWindow(at: fixture.location("Documents"))
        #expect(spare.isSpare)
        let spareController = fixture.makeController(spare)
        spareController.prepareHidden()
        let spareFrame = try #require(spareController.window?.frame)
        let (window, controller) = try await controller(fixture)
        #expect(!ExplorerWindowController.cascadeFrames(excluding: controller, app: fixture.app).contains(spareFrame),
                "the spare's frame is no cascade origin")
        #expect(controller.window?.frame == spareFrame, "the new window takes the centred default frame, like the spare")
        // An ordinary window is a cascade origin.
        let other = try await fixture.openWindow(at: "Documents")
        let otherController = fixture.makeController(other)
        #expect(otherController.window?.frame != controller.window?.frame, "a second ordinary window cascades")
        #expect(ExplorerWindowController.cascadeFrames(excluding: otherController, app: fixture.app).contains { $0 == controller.window?.frame })
        _ = window
        fixture.app.discardSpare(spare)
        spareController.window?.close()
    }

    @Test func closingTheWindowClosesItsModel() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        let nsWindow = try #require(controller.window)
        #expect(controller.windowShouldClose(nsWindow))
        #expect(!fixture.app.windows.contains { $0 === window })
    }

    // MARK: Field editors (NAV-034, SRCH-008, OPS-G001)

    @Test func fieldsGetTheirOwnEditors() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await controller(fixture)
        let nsWindow = try #require(controller.window)
        #expect(controller.windowWillReturnFieldEditor(nsWindow, to: controller.navigationBar.addressBar.field) is AddressFieldEditor)
        #expect(controller.windowWillReturnFieldEditor(nsWindow, to: controller.navigationBar.search.field) is SearchFieldEditor)
        #expect(controller.windowWillReturnFieldEditor(nsWindow, to: NSTextField()) == nil)
        let rename = NSTextField()
        rename.cell = FileNameTextFieldCell(textCell: "")
        #expect(controller.windowWillReturnFieldEditor(nsWindow, to: rename) is FileNameFieldEditor)
    }

    // MARK: Slots (round 2 extension points)

    @Test func commandBarAndStatusBarSlotsResizeTheBody() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await controller(fixture)
        controller.setCommandBar(nil, height: 0)
        controller.setStatusBar(nil, height: 0)
        controller.layoutChrome()
        let before = try #require(controller.layout?.body)
        let commandBar = NSView()
        let statusBar = NSView()
        controller.setCommandBar(commandBar, height: 40)
        controller.setStatusBar(statusBar, height: 22)
        controller.layoutChrome()
        let after = try #require(controller.layout)
        #expect(after.body.minY == before.minY + 40)
        #expect(after.body.height == before.height - 62)
        #expect(commandBar.frame.height == 40)
        #expect(statusBar.frame.height == 22)
        #expect(commandBar.superview === controller.chromeContent)
        controller.setCommandBar(nil, height: 0)
        controller.layoutChrome()
        #expect(controller.layout?.body.minY == before.minY)
    }

    @Test func contentProviderSwapsTheContentPerTab() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture, tabs: ["Second"])
        var controllers: [UUID: NSViewController] = [:]
        controller.contentProvider = { tab in
            if let existing = controllers[tab.id] { return existing }
            let content = EmptyContentViewController()
            controllers[tab.id] = content
            return content
        }
        let first = try #require(window.activeTab)
        let items = controller.bodySplitViewController.splitViewItems.map(ObjectIdentifier.init)
        #expect(controller.currentContentViewController === controllers[first.id])
        #expect(controller.contentHost.children.contains { $0 === controllers[first.id] })
        window.select(window.tabs[1])
        try await eventuallyOnMain { controller.currentContentViewController === controllers[window.tabs[1].id] }
        // The body keeps its split items; the content item hosts the tab's controller (TABS-G16).
        #expect(controller.bodySplitViewController.splitViewItems.map(ObjectIdentifier.init) == items)
        #expect(controller.contentHost.children.count == 1)
        #expect(controller.contentHost.children.first === controllers[window.tabs[1].id])
    }

    // MARK: Key-view loop (A11Y-G047)

    @Test func keyViewLoopRunsFromTheStripThroughTheBarsToTheContent() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture, tabs: ["Two"])
        controller.updateKeyViewLoop()
        let order = controller.keyViewOrder
        let activeID = try #require(window.activeTabID)
        let activeTab = try #require(controller.tabStrip.view(for: activeID))
        #expect(order.first === activeTab)
        let address = try #require(order.firstIndex { $0 === controller.navigationBar.addressBar.field })
        let search = try #require(order.firstIndex { $0 === controller.navigationBar.search.field })
        let content = try #require(order.firstIndex { $0 === controller.currentContentViewController.view })
        #expect(address < search && search < content)
        #expect(controller.navigationBar.search.field.nextKeyView === order[search + 1])
        #expect(order.last?.nextKeyView === order.first)
        #expect(controller.window?.autorecalculatesKeyViewLoop == false)
        let pane = NSView()
        controller.setKeyViews([pane], for: .navigationPane)
        let withPane = controller.keyViewOrder
        let paneIndex = try #require(withPane.firstIndex { $0 === pane })
        #expect(paneIndex > (withPane.firstIndex { $0 === controller.navigationBar.search.field } ?? 0))
        #expect(paneIndex < (withPane.firstIndex { $0 === controller.currentContentViewController.view } ?? 0))
    }

    // MARK: Banner (NAV-084, NAV-152)

    @Test func theActiveTabsBannerFloatsAtTheTopOfTheContentAndCloses() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        let tab = try #require(window.activeTab)
        let banner = controller.bannerView
        fixture.app.keyWindowID = window.id
        #expect(banner.isHidden)
        tab.showBanner("“Old” was deleted.")
        try await eventuallyOnMain("the banner appears") { banner.content != nil }
        #expect(!banner.isHidden)
        #expect(banner.textField.stringValue == "“Old” was deleted.")
        #expect(banner.accessibilityLabel() == "“Old” was deleted.")
        let layout = try #require(controller.layout)
        #expect(banner.frame.minY == layout.body.minY + NavigationBannerView.topMargin, "under the command bar")
        #expect(banner.frame.width <= NavigationBannerView.maximumWidth && banner.frame.width > 100)
        let content = controller.rootView.convert(controller.currentContentViewController.view.bounds, from: controller.currentContentViewController.view)
        #expect(abs(banner.frame.midX - content.midX) <= 1, "centred over the content area")
        fixture.scheduler.advance(by: 1)
        #expect(fixture.fakes.announcements.texts.contains("“Old” was deleted."), "VoiceOver hears the banner")
        banner.closeButton.performClick(nil)
        #expect(tab.banner == nil)
        try await eventuallyOnMain("the banner hides") { banner.content == nil && banner.isHidden }
    }

    @Test func aBannerWithButtonsStaysAndRunsTheChosenAction() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture)
        let tab = try #require(window.activeTab)
        var chosen: [String] = []
        let banner = NavigationBanner(text: "MacExplorer quit unexpectedly.", actions: [
            .init(id: "reopen", title: "Reopen Windows", isDefault: true), .init(id: "ignore", title: "Ignore"),
        ])
        tab.showBanner(banner) { chosen.append($0) }
        try await eventuallyOnMain("the banner shows its buttons") { controller.bannerView.actionButtons.count == 2 }
        #expect(controller.bannerView.actionButtons.map(\.title) == ["Reopen Windows", "Ignore"])
        fixture.scheduler.advance(by: TabModel.bannerDuration + 1)
        #expect(tab.banner != nil, "TAB-072: a banner with a choice has no time limit (A11Y-G026)")
        controller.bannerView.performAction("reopen")
        try await eventuallyOnMain("the handler runs") { chosen == ["reopen"] }
        #expect(tab.banner == nil)
        try await eventuallyOnMain("the banner hides") { controller.bannerView.content == nil }
    }

    @Test func theBannerClosesAfterFiveSecondsAndFollowsTheActiveTab() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await controller(fixture, tabs: ["Downloads"])
        let first = try #require(window.activeTab)
        first.showBanner("“A” no longer exists.")
        try await eventuallyOnMain { controller.bannerView.content?.text == "“A” no longer exists." }
        window.select(window.tabs[1])
        try await eventuallyOnMain("the other tab has no banner") { controller.bannerView.content == nil }
        window.select(first)
        try await eventuallyOnMain { controller.bannerView.content != nil }
        fixture.scheduler.advance(by: TabModel.bannerDuration + 0.1)
        try await eventuallyOnMain("closed after 5 s") { controller.bannerView.content == nil && controller.bannerView.isHidden }
    }

    @Test func theBannerWrapsLongTextsOnTwoLinesAndMirrorsInRightToLeft() async throws {
        let banner = NavigationBannerView(environment: nil)
        var model = NavigationBanner(text: String(repeating: "Long folder name ", count: 12))
        banner.show(.init(model))
        let size = banner.preferredSize(forAreaWidth: 900)
        #expect(size.width == NavigationBannerView.maximumWidth)
        #expect(size.height > banner.preferredSize(forAreaWidth: 2000).height - 1)
        model = NavigationBanner(text: "Short")
        banner.show(.init(model))
        #expect(banner.preferredSize(forAreaWidth: 900).width < 200)
        #expect(banner.preferredSize(forAreaWidth: 200).width <= 200 - 2 * NavigationBannerView.sideMargin + 1)
        banner.frame = NSRect(origin: .zero, size: banner.preferredSize(forAreaWidth: 900))
        banner.userInterfaceLayoutDirection = .rightToLeft
        banner.layoutSubtreeIfNeeded()
        #expect(banner.closeButton.frame.minX < banner.symbolView.frame.minX, "the close button is on the left in right-to-left layouts")
        #expect(banner.accessibilityChildren()?.count == 1)
    }

    @Test func bannerButtonsReportTheirActionAndSitBeforeTheCloseButton() async throws {
        let banner = NavigationBannerView(environment: nil)
        var chosen: [String] = []
        banner.onAction = { chosen.append($0) }
        var closed = 0
        banner.onClose = { closed += 1 }
        let text = "MacExplorer quit unexpectedly. Do you want to reopen the windows from last time?"
        banner.show(.init(id: UUID(), text: text, actions: [.init(id: "reopen", title: "Reopen Windows", isDefault: true), .init(id: "ignore", title: "Ignore")]))
        #expect(banner.actionButtons.map(\.title) == ["Reopen Windows", "Ignore"])
        #expect(banner.actionButtons.first?.tintProminence == .primary, "the default choice is emphasized")
        #expect(banner.actionButtons.last?.tintProminence == .secondary)
        let size = banner.preferredSize(forAreaWidth: 1200)
        #expect(size.width <= NavigationBannerView.maximumWidthWithActions)
        banner.frame = NSRect(origin: .zero, size: size)
        banner.layoutSubtreeIfNeeded()
        let reopen = banner.actionButtons[0].frame
        let ignore = banner.actionButtons[1].frame
        #expect(banner.textField.frame.maxX <= reopen.minX, "the text ends before the buttons")
        #expect(reopen.maxX <= ignore.minX && ignore.maxX <= banner.closeButton.frame.minX, "reading order: text, buttons, close")
        #expect(banner.textField.frame.height > 17, "the long text wraps")
        banner.actionButtons[1].performClick(nil)
        banner.performAction("reopen")
        #expect(chosen == ["ignore", "reopen"])
        banner.actionButtons[0].cancelOperation(nil)
        #expect(closed == 1, "⎋ on a button closes the banner")
        #expect(banner.accessibilityChildren()?.count == 3 || banner.isHidden)
        banner.show(.init(id: UUID(), text: "Plain"))
        #expect(banner.actionButtons.isEmpty)
    }
}
