import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The window's areas (§5.2, PANE-001, PANE-069, PANE-081, PANE-100, CMD-001, D-20, A11Y-G047,
/// NAV-092): split items, global visibility, per-window widths, exclusivity, the preview host and
/// focus cycling across every region.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct WindowPanesTests {
    // MARK: Installation

    @Test func aWindowShowsTheCommandBarNavigationPaneAndStatusBar() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await fixture.paneWindow()
        let panes = controller.panes
        #expect(controller.commandBarView === panes.commandBar)
        #expect(controller.statusBarView === panes.statusBar)
        #expect(!panes.navigationItem.isCollapsed)
        #expect(panes.rightItem.isCollapsed)
        #expect(panes.navigationItem.behavior == .sidebar)
        #expect(panes.rightItem.behavior == .inspector)
        let items = controller.bodySplitViewController.splitViewItems
        #expect(items.first === panes.navigationItem)
        #expect(items.last === panes.rightItem)
        #expect(items.contains(controller.contentItem))
        #expect(panes.navigationPane.isPaneActive)
        #expect(window.preview === controller)
        #expect(controller.layout?.commandBar.height == CommandBarView.height)
        #expect(controller.layout?.statusBar.height == StatusBarView.height)
    }

    @Test func barsHideAndShowInEveryWindow() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, first) = try await fixture.paneWindow()
        let (_, second) = try await fixture.paneWindow(at: "Downloads")
        try await fixture.set(false, for: AppSettings.Keys.uiCommandBarVisible)
        try await fixture.set(false, for: AppSettings.Keys.viewShowStatusBar)
        for controller in [first, second] {
            controller.panes.visibilityChanged()
            #expect(controller.commandBarView == nil)
            #expect(controller.statusBarView == nil)
        }
        try await fixture.set(true, for: AppSettings.Keys.uiCommandBarVisible)
        first.panes.visibilityChanged()
        #expect(first.commandBarView === first.panes.commandBar)
    }

    // MARK: Navigation pane (PANE-001)

    @Test func hidingTheNavigationPaneInEveryWindowMovesFocusToTheContent() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await fixture.paneWindow()
        let (_, other) = try await fixture.paneWindow(at: "Downloads")
        let browser = RecordingBrowserViewController()
        window.activeTab?.browserView = browser
        #expect(controller.panes.navigationPane.focusTree())
        #expect(controller.currentFocusStop == .navigationPane)
        try await fixture.set(false, for: AppSettings.Keys.uiNavigationPaneVisible)
        controller.panes.visibilityChanged()
        other.panes.visibilityChanged()
        #expect(controller.panes.navigationItem.isCollapsed)
        #expect(other.panes.navigationItem.isCollapsed)
        #expect(browser.calls.contains("focusItemList"))
        #expect(!controller.panes.navigationPane.isPaneActive)
        // F6 skips the hidden pane.
        controller.focus(stop: .commandBar)
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop != .navigationPane)
    }

    @Test func widthsAreClampedPerWindowAndNewWindowsUseTheLastWidth() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller) = try await fixture.paneWindow()
        window.navigationPaneWidth = 600
        #expect(controller.panes.navigationPaneWidth == 480)
        window.navigationPaneWidth = 90
        #expect(controller.panes.navigationPaneWidth == 150)
        window.navigationPaneWidth = 300
        controller.panes.applyWidths()
        controller.bodySplitViewController.view.layoutSubtreeIfNeeded()
        #expect(abs(controller.panes.navigationPane.view.frame.width - 300) < 2)
        // A width the user dragged becomes the default for new windows after the drag settles.
        controller.panes.recordWidthsFromLayout()
        fixture.scheduler.advance(by: 0.35)
        try await eventuallyOnMain("remembered") { abs(fixture.app.settings[AppSettings.Keys.uiNavigationPaneWidth] - 300) < 2 }
        let (newWindow, newController) = try await fixture.paneWindow(at: "Downloads")
        #expect(newWindow.navigationPaneWidth == nil)
        #expect(abs(newController.panes.navigationPaneWidth - 300) < 2)
        // Open windows keep their own width.
        window.navigationPaneWidth = 250
        #expect(abs(newController.panes.navigationPaneWidth - 300) < 2)
    }

    // MARK: Details and preview pane (PANE-069, PANE-081)

    @Test func theSmallestWindowWithBothPanesKeepsTheContentAtItsMinimumWidth() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await fixture.paneWindow()
        controller.contentProvider = { _ in NSViewController.standIn() }
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        controller.panes.visibilityChanged()
        controller.window?.setContentSize(WindowPlacementController.minimumSize)
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.bodySplitViewController.splitView.adjustSubviews()
        controller.bodySplitViewController.view.layoutSubtreeIfNeeded()
        #expect(controller.contentItem.minimumThickness == ExplorerWindowController.contentMinimumWidth)
        let content = controller.currentContentViewController.view.frame.width
        #expect(content >= ExplorerWindowController.contentMinimumWidth - 0.5)
        #expect(!controller.panes.rightItem.isCollapsed)
        #expect(controller.panes.rightItem.viewController.view.frame.width >= controller.panes.rightItem.minimumThickness - 0.5)
        #expect(controller.panes.navigationItem.viewController.view.frame.width >= controller.panes.navigationItem.minimumThickness - 0.5)
    }

    @Test func detailsAndPreviewAreMutuallyExclusiveAndStackWithTheSetting() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await fixture.paneWindow()
        let panes = controller.panes
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        panes.visibilityChanged()
        #expect(panes.rightPane.mode == .details)
        #expect(!panes.rightItem.isCollapsed)
        #expect(panes.rightItem.minimumThickness == 220 && panes.rightItem.maximumThickness == 600)
        #expect(panes.rightPane.details?.model.isFollowing == true)
        try await fixture.set(AppSettings.RightPane.preview, for: AppSettings.Keys.uiRightPane)
        panes.visibilityChanged()
        #expect(panes.rightPane.mode == .preview)
        #expect(panes.rightItem.maximumThickness == 900)
        #expect(panes.rightPane.details?.model.isFollowing == false)
        try await fixture.set(true, for: AppSettings.Keys.viewPreviewShowWithDetailsPane)
        panes.visibilityChanged()
        #expect(panes.rightPane.mode == .stacked)
        #expect(panes.rightPane.details != nil && panes.rightPane.preview != nil)
        try await fixture.set(AppSettings.RightPane.none, for: AppSettings.Keys.uiRightPane)
        panes.visibilityChanged()
        #expect(panes.rightPane.mode == .none)
        #expect(panes.rightItem.isCollapsed)
        #expect(RightPaneMode(settings: fixture.app.settings) == .none)
        #expect(LocalizationOverride.withLanguage("de") { AccessibleControlLabel.previewPane.label } == "Vorschaubereich")
    }

    @Test func theDetailsButtonTogglesThePaneThroughTheCommand() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let (_, controller) = try await fixture.paneWindow()
        let details = try #require(controller.panes.commandBar.buttons[.viewDetailsPane])
        details.primaryAction?([])
        try await eventuallyOnMain("details shown") { fixture.app.settings[AppSettings.Keys.uiRightPane] == .details }
        controller.panes.visibilityChanged()
        controller.panes.commandBar.update()
        #expect(details.isPressed)
        #expect(controller.panes.rightPane.mode == .details)
    }

    @Test func thePreviewPaneFollowsTheSelectionAfterTheDebounceAndCancelsTheRunningRender() async throws {
        let fixture = try await ChromeFixture.make()
        let provider = RecordingPreviewProvider(delay: .seconds(30))
        fixture.dependencies.previewPaneFactory = { PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [provider])) }
        fixture.files(["a.txt", "b.txt"])
        // The registry reads the files on disk.
        for name in ["a.txt", "b.txt"] {
            #expect(FileManager.default.createFile(atPath: fixture.home + "/Documents/" + name, contents: Data("text".utf8)))
        }
        let (window, controller) = try await fixture.paneWindow()
        try await fixture.set(AppSettings.RightPane.preview, for: AppSettings.Keys.uiRightPane)
        controller.panes.visibilityChanged()
        let host = controller.panes.rightPane
        #expect(host.previewSelection == .none)
        try fixture.select(["a.txt"], in: window.activeTab)
        try await fixture.advance(until: "the selection reaches the pane") {
            if case .single(let item) = host.previewSelection { return item.url.lastPathComponent == "a.txt" }
            return false
        }
        try await eventuallyOnMain("renders a.txt") { provider.rendered.contains { $0.lastPathComponent == "a.txt" } }
        try fixture.select(["b.txt"], in: window.activeTab)
        try await fixture.advance(until: "b.txt") {
            if case .single(let item) = host.previewSelection { return item.url.lastPathComponent == "b.txt" }
            return false
        }
        try await eventuallyOnMain("a.txt was cancelled") { provider.cancelled.contains { $0.lastPathComponent == "a.txt" } }
        try fixture.select(["a.txt", "b.txt"], in: window.activeTab)
        try await fixture.advance(until: "multiple") {
            if case .multiple(let count, _) = host.previewSelection { return count == 2 }
            return false
        }
    }

    @Test func previewSettingsComeFromAppendixB() async throws {
        let fixture = try await ChromeFixture.make(settings: [AppSettings.Keys.viewShowRichPreviews.name: .bool(false),
                                                              AppSettings.Keys.viewNetworkPreviewAutoLoadLimitMB.name: .int(10)])
        let settings = RightPaneViewController.previewSettings(fixture.app.settings)
        #expect(!settings.showRichPreviews)
        #expect(settings.networkAutoLoadLimitMB == 10)
        #expect(settings.blockDownloadedWebFiles)
    }

    @Test func quickLookIsForwardedToTheBrowserHost() async throws {
        let fixture = try await ChromeFixture.make()
        let host = RecordingPreviewController()
        fixture.dependencies.quickLook = { _ in host }
        let (_, controller) = try await fixture.paneWindow()
        controller.closeQuickLook()
        #expect(host.calls == ["close"])
        #expect(!controller.isQuickLookVisible)
    }

    // MARK: Focus (NAV-092, D-20, A11Y-G047)

    @Test func f6VisitsEveryRegionInOrderAndShiftF6Reverses() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let (_, controller) = try await fixture.paneWindow(tabs: ["Downloads"])
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        controller.panes.visibilityChanged()
        // A focusable content view stands in for the browser view.
        let content = FocusableTestView(frame: NSRect(x: 0, y: 0, width: 50, height: 50))
        controller.currentContentViewController.view.addSubview(content)
        controller.registerFocusArea(.content, responder: { content }, isVisible: { true })
        let expected: [FocusStop] = [.tabStrip, .addressBar, .searchField, .commandBar, .navigationPane, .content, .rightPane, .statusBar]
        controller.focus(stop: .tabStrip)
        var visited: [FocusStop?] = [controller.currentFocusStop]
        for _ in 1..<expected.count {
            controller.moveFocus(forward: true)
            visited.append(controller.currentFocusStop)
        }
        #expect(visited == expected.map { Optional($0) })
        controller.moveFocus(forward: true)
        #expect(controller.currentFocusStop == .tabStrip)
        controller.moveFocus(forward: false)
        #expect(controller.currentFocusStop == .statusBar)
        controller.moveFocus(forward: false)
        #expect(controller.currentFocusStop == .rightPane)
    }

    @Test func theKeyViewLoopRunsThroughTheBarsAndPanes() async throws {
        let fixture = try await ChromeFixture.make()
        let (_, controller) = try await fixture.paneWindow()
        try await fixture.set(AppSettings.RightPane.details, for: AppSettings.Keys.uiRightPane)
        controller.panes.visibilityChanged()
        let order = controller.keyViewOrder
        let search = try #require(order.firstIndex { $0 === controller.navigationBar.search.field })
        let firstButton = try #require(order.firstIndex { $0 is CommandBarButton })
        let outline = try #require(order.firstIndex { $0 === controller.panes.navigationPane.outline })
        let content = try #require(order.firstIndex { $0 === controller.currentContentViewController.view })
        let right = try #require(order.firstIndex { $0 === controller.panes.rightPane.view })
        let status = try #require(order.firstIndex { $0 === controller.panes.statusBar.viewButtons })
        #expect(search < firstButton && firstButton < outline && outline < content && content < right && right < status)
        #expect(order.last?.nextKeyView === order.first)
    }
}

/// A view that takes keyboard focus (focus-cycle tests).
final class FocusableTestView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

extension NSViewController {
    /// A plain content controller (the browser view stands in).
    static func standIn() -> NSViewController {
        let controller = NSViewController()
        controller.view = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        return controller
    }
}
