import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Clicks in the title-bar row reach the tabs and their close buttons (TAB-004, TAB-026). The
/// strip's scroll view keeps no automatic title-bar inset: macOS 27's clip view ignores clicks in
/// that inset, which covered the whole strip and sent every click to the empty strip.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabStripHitTestingTests {
    private func controller(_ fixture: ChromeFixture) async throws -> (WindowModel, ExplorerWindowController, NSView) {
        fixture.folders(["H1", "H2", "H3"])
        let window = try await fixture.openWindow(at: "H1", tabs: ["H2", "H3"])
        let controller = fixture.makeController(window)
        let nsWindow = try #require(controller.window)
        nsWindow.setFrame(NSRect(x: 100, y: 100, width: 1200, height: 700), display: false)
        controller.layoutChrome()
        controller.tabStrip.synchronize()
        controller.tabStrip.layoutSubtreeIfNeeded()
        return (window, controller, try #require(nsWindow.contentView?.superview))
    }

    /// Delivers a middle-button event the way the window does: to the view the frame view hits.
    /// The window is never shown, so the event carries screen coordinates and no window.
    private func middle(_ type: NSEvent.EventType, at point: NSPoint, frameView: NSView) {
        let screen = frameView.window?.convertPoint(toScreen: point) ?? point
        let event = Events.middle(type, at: screen, in: nil)
        let target = frameView.hitTest(point)
        if type == .otherMouseDown { target?.otherMouseDown(with: event) } else { target?.otherMouseUp(with: event) }
    }

    @Test func tabsAndTheirCloseButtonsReceiveTheirClicks() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, frameView) = try await controller(fixture)
        let strip = controller.tabStrip
        #expect(!strip.scrollView.automaticallyAdjustsContentInsets)
        for tab in window.tabs {
            let view = try #require(strip.view(for: tab.id))
            #expect(!view.closeButton.isHidden)
            #expect(frameView.hitTest(Events.center(of: view.closeButton)) === view.closeButton)
            let icon = view.convert(NSPoint(x: view.iconFrame.midX, y: view.iconFrame.midY), to: nil)
            let hit = try #require(frameView.hitTest(icon))
            #expect(hit === view || hit.isDescendant(of: view))
        }
    }

    @Test func middleClicksCloseTabsAndOpenTabsOnlyOnFreeSpace() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, controller, frameView) = try await controller(fixture)
        let strip = controller.tabStrip
        let second = try #require(strip.view(for: window.tabs[1].id))
        middle(.otherMouseDown, at: Events.center(of: second), frameView: frameView)
        middle(.otherMouseUp, at: Events.center(of: second), frameView: frameView)
        try await eventuallyOnMain("the middle-clicked tab closes") { window.tabs.count == 2 }
        #expect(!fixture.log.commands.contains(.tabNew))
        strip.synchronize()
        strip.layoutSubtreeIfNeeded()
        let free = strip.convert(NSPoint(x: strip.bounds.maxX - 20, y: strip.bounds.midY), to: nil)
        // A press on a tab released on free space opens and closes nothing.
        let first = try #require(strip.view(for: window.tabs[0].id))
        middle(.otherMouseDown, at: Events.center(of: first), frameView: frameView)
        middle(.otherMouseUp, at: free, frameView: frameView)
        await fixture.settle()
        #expect(window.tabs.count == 2)
        #expect(!fixture.log.commands.contains(.tabNew))
        middle(.otherMouseDown, at: free, frameView: frameView)
        middle(.otherMouseUp, at: free, frameView: frameView)
        try await eventuallyOnMain("a middle click on free strip space opens a tab") { window.tabs.count == 3 }
        #expect(fixture.log.last(.tabNew)?.surface == .tabStrip)
    }
}
