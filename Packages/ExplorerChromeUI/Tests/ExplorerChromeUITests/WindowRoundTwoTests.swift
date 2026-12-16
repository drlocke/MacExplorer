import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Window criteria of the second acceptance round: frames whose screen is gone are clamped
/// onto the current screens (TABS-G7), the prepared spare window (VIEWS-G221) and the tab strip
/// and navigation bar following a live text-size change (A11Y-G081, A11Y-G083).
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct WindowRoundTwoTests {
    // MARK: TABS-G7 · Frames on vanished screens

    @Test func aFrameWhoseScreenIsGoneIsClampedOntoTheCurrentScreens() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Placed"])
        let model = try await fixture.openWindow(at: "Placed")
        let controller = fixture.makeController(model)
        let window = try #require(controller.explorerWindow)
        #expect(window.screenProvider === fixture.screens)
        // A frame on a display that is no longer connected (far right of the only screen).
        let lost = NSRect(x: 5_000, y: 3_000, width: 900, height: 600)
        let constrained = window.constrainFrameRect(lost, to: nil)
        let screen = try #require(fixture.screens.screens.first)
        #expect(constrained.intersects(screen.visibleFrame.cgRect), "the window is reachable again: \(constrained)")
        #expect(constrained.width >= WindowPlacementController.minimumSize.width)
        #expect(WindowPlacer.satisfiesInvariant(WindowPlacer.Rect(constrained), screens: fixture.screens.screens,
                                                minSize: WindowPlacer.Size(width: window.minSize.width, height: window.minSize.height)))
        // Full-screen windows keep AppKit's own constraint (their frame is the screen's).
        #expect(!window.styleMask.contains(.fullScreen))
    }

    // MARK: VIEWS-G221 · The spare window

    @Test func aPreparedSpareWindowIsBuiltOffScreenAndRevealedAtAFrame() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Spare"])
        let model = try await fixture.openWindow(at: "Spare")
        let controller = fixture.makeController(model)
        let window = try #require(controller.window)
        controller.prepareHidden()
        #expect(!window.isVisible, "never ordered front while it waits")
        #expect(window.alphaValue == 1, "never hidden with alpha 0")
        #expect(!window.isRestorable)
        #expect(window.isExcludedFromWindowsMenu)
        #expect(controller.layout != nil, "the chrome is laid out")
        #expect(controller.navigationBar.frame.width > 0)
        let frame = NSRect(x: 120, y: 140, width: 1_000, height: 700)
        controller.revealSpare(frame: frame)
        defer { window.orderOut(nil) }
        #expect(abs(window.frame.minX - frame.minX) < 0.5 && abs(window.frame.width - frame.width) < 0.5)
        #expect(window.isVisible)
        #expect(!window.isExcludedFromWindowsMenu)
        #expect(window.isRestorable)
        // MacExplorer placed it: the frame is not recorded as a user move.
        #expect(!controller.placement.isApplyingPlacement)
    }

    @Test func aSpareWindowIsNoTargetForTornOutTabs() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["SpareTarget"])
        let model = try await fixture.openWindow(at: "SpareTarget")
        let controller = fixture.makeController(model)
        controller.prepareHidden()
        let candidates = TabStripRegistry.mergeCandidates(excluding: nil)
        #expect(!candidates.contains { $0 === controller.tabStrip }, "a hidden spare window never takes a dragged tab")
    }

    // MARK: A11Y-G081 · Live text size

    @Test func aLiveTextSizeChangeRelayoutsTheTabStripAndTheNavigationBar() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Scaled", "Other"])
        let scale = TextScale(customFactor: 1)
        fixture.dependencies.textScale = scale
        let model = try await fixture.openWindow(at: "Scaled", tabs: ["Other"])
        let controller = fixture.makeController(model)
        controller.layoutChrome()
        let regular = try #require(controller.layout)
        let strip = controller.tabStrip
        let bar = controller.navigationBar
        let tab = try #require(strip.view(for: model.tabs[0].id))
        #expect(regular.navigationBar.height == 36)
        #expect(tab.titleFont.pointSize == Typography().pointSize(.body))
        #expect(bar.addressBar.breadcrumb.font.pointSize == Typography().pointSize(.body))
        let regularTabHeight = strip.tabHeight

        // Settings ▸ Accessibility ▸ Text size 175 %: the open window follows without a restart.
        scale.customFactor = 1.75
        try await eventuallyOnMain("the window applies the new text size") { strip.textScale == 1.75 && bar.textScale == 1.75 }
        controller.layoutChrome()
        strip.layoutSubtreeIfNeeded()
        bar.layoutSubtreeIfNeeded()
        let large = try #require(controller.layout)
        let body = Typography(scale: 1.75).pointSize(.body)
        #expect(tab.titleFont.pointSize == body, "the tab titles take the scaled body font")
        #expect(strip.tabHeight > regularTabHeight, "the tabs grow")
        #expect(tab.frame.height == strip.tabHeight)
        #expect(large.titleRow.height >= strip.tabHeight + 6, "the title-bar row holds the taller tabs")
        #expect(large.navigationBar.height == NavigationBarView.height(forTextScale: 1.75))
        #expect(large.navigationBar.height > regular.navigationBar.height, "the navigation bar grows")
        #expect(large.body.minY > regular.body.minY, "the content moves down below the taller rows")
        #expect(bar.addressBar.breadcrumb.font.pointSize == body)
        #expect(bar.addressBar.breadcrumb.segmentViews.allSatisfy { $0.font.pointSize == body })
        #expect(bar.addressBar.field.font?.pointSize == body)
        #expect(bar.search.field.font?.pointSize == body)
        #expect(bar.addressBar.frame.height == NavigationBarView.controlHeight(forTextScale: 1.75))
        #expect(bar.addressBar.frame.height > NavigationBarView.controlHeight)

        // A tab opened afterwards gets the scaled font too; Default Size returns to 100 %.
        let opened = model.openTab(at: fixture.location("Scaled"), activate: false)
        strip.synchronize()
        let added = try #require(strip.view(for: opened.id))
        #expect(added.titleFont.pointSize == body)
        scale.customFactor = nil
        try await eventuallyOnMain("the window returns to 100 %") { strip.textScale == 1 && bar.textScale == 1 }
        controller.layoutChrome()
        #expect(controller.layout?.navigationBar.height == regular.navigationBar.height)
        #expect(controller.layout?.titleRow.height == regular.titleRow.height)
        #expect(tab.titleFont.pointSize == Typography().pointSize(.body))
    }
}
