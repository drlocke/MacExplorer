import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// Scripted tab drags (TAB-016, TAB-017, TAB-018, TAB-082): the tracking loop's steps are fed with
/// screen points computed from the strip's layout.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct TabDragControllerTests {
    /// A window with tabs and its strip hosted in an off-screen window.
    private func setUp(_ fixture: ChromeFixture, tabs names: [String]) async throws -> (WindowModel, TabStripView) {
        fixture.folders(names)
        let window = try await fixture.openWindow(at: names[0], tabs: Array(names.dropFirst()))
        let strip = fixture.makeStrip(window, width: 1000)
        return (window, strip)
    }

    /// The screen point at the centre of a tab plus an offset.
    private func point(of tabID: UUID, in strip: TabStripView, dx: CGFloat = 0, dy: CGFloat = 0) throws -> NSPoint {
        let view = try #require(strip.view(for: tabID))
        let window = try #require(strip.window)
        let inWindow = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        let screen = window.convertPoint(toScreen: inWindow)
        return NSPoint(x: screen.x + dx, y: screen.y + dy)
    }

    // MARK: Reorder (TAB-016)

    @Test func draggingTheFirstTabOverTwoOthersPlacesItThird() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, strip) = try await setUp(fixture, tabs: ["R1", "R2", "R3", "R4"])
        let moved = window.tabs[0]
        let width = CGFloat(try #require(strip.currentLayout?.tabWidth))
        let controller = strip.dragController
        let start = try point(of: moved.id, in: strip)
        controller.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: width / 2, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 2, y: start.y), time: 0.1)
        #expect(controller.session?.phase == .pending)
        controller.move(to: NSPoint(x: start.x + width * 2, y: start.y), time: 0.2)
        #expect(controller.session?.phase == .reordering)
        #expect(strip.reorderState?.gapIndex == 2)
        #expect(strip.suppressesToolTips)
        controller.finish(at: NSPoint(x: start.x + width * 2, y: start.y))
        #expect(window.tabs[2] === moved)
        #expect(strip.reorderState == nil)
        #expect(!strip.suppressesToolTips)
    }

    @Test func aTwoPointMovementIsNoDrag() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, strip) = try await setUp(fixture, tabs: ["A1", "A2"])
        let order = window.tabs.map(\.id)
        let controller = strip.dragController
        let start = try point(of: order[0], in: strip)
        controller.begin(tabID: order[0], screenPoint: start, pointInTab: NSPoint(x: 10, y: 10), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 2, y: start.y), time: 0.1)
        controller.finish(at: NSPoint(x: start.x + 2, y: start.y))
        #expect(window.tabs.map(\.id) == order)
    }

    @Test func escapeRestoresTheOriginalOrder() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, strip) = try await setUp(fixture, tabs: ["E1", "E2", "E3"])
        let order = window.tabs.map(\.id)
        let width = CGFloat(try #require(strip.currentLayout?.tabWidth))
        let controller = strip.dragController
        let start = try point(of: order[0], in: strip)
        controller.begin(tabID: order[0], screenPoint: start, pointInTab: NSPoint(x: width / 2, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + width * 2, y: start.y), time: 0.1)
        controller.cancel()
        #expect(window.tabs.map(\.id) == order)
        #expect(strip.reorderState == nil)
    }

    @Test func draggingNearAnOverflowedEdgeAutoScrolls() async throws {
        let fixture = try await ChromeFixture.make()
        let names = (1...30).map { "O\($0)" }
        fixture.folders(names)
        let window = try await fixture.openWindow(at: names[0], tabs: Array(names.dropFirst()))
        window.select(window.tabs[0])
        let strip = fixture.makeStrip(window, width: 800)
        let controller = strip.dragController
        let start = try point(of: window.tabs[0].id, in: strip)
        controller.begin(tabID: window.tabs[0].id, screenPoint: start, pointInTab: NSPoint(x: 50, y: 16), onIcon: false, time: 0)
        let stripScreen = try #require(strip.screenFrame)
        let visibleEnd = NSPoint(x: stripScreen.minX + strip.scrollView.frame.maxX - 5, y: start.y)
        controller.move(to: visibleEnd, time: 0.1)
        #expect(controller.session?.phase == .reordering)
        let before = strip.scrollOffset
        controller.tick(time: 0.2)
        #expect(strip.scrollOffset > before)
        controller.cancel()
    }

    // MARK: Tear-out (TAB-017)

    @Test func draggingOutOfTheStripMovesTheTabToANewWindowAndEscapeBringsItBack() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, strip) = try await setUp(fixture, tabs: ["T1", "T2", "T3"])
        let moved = window.tabs[1]
        var floating: NSWindow?
        strip.dragController.windowForModel = { model in
            guard model !== window else { return strip.window }
            if floating == nil {
                floating = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
                floating?.isReleasedWhenClosed = false
            }
            return floating
        }
        strip.dragController.mergeCandidates = { _ in [] }
        let controller = strip.dragController
        let start = try point(of: moved.id, in: strip)
        controller.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 10, y: start.y), time: 0.1)
        controller.move(to: NSPoint(x: start.x + 10, y: start.y - 80), time: 0.2)
        #expect(controller.session?.phase == .detached)
        #expect(!window.tabs.contains { $0 === moved })
        #expect(fixture.app.windows.count == 2)
        let newWindow = try #require(moved.window)
        #expect(newWindow !== window)
        #expect(floating?.frame.size == strip.window?.frame.size)
        controller.cancel()
        #expect(window.tabs[1] === moved)
        try await eventuallyOnMain { fixture.app.windows.count == 1 }
        floating?.close()
    }

    @Test func tearingOutTheOnlyTabMovesItsWindow() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, strip) = try await setUp(fixture, tabs: ["Only"])
        let host = try #require(strip.window)
        strip.dragController.windowForModel = { _ in host }
        strip.dragController.mergeCandidates = { _ in [] }
        let original = host.frame
        let controller = strip.dragController
        let start = try point(of: window.tabs[0].id, in: strip)
        controller.begin(tabID: window.tabs[0].id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 50, y: start.y - 30), time: 0.1)
        #expect(controller.session?.phase == .detached)
        #expect(controller.session?.movesSourceWindow == true)
        #expect(host.frame.origin.x == original.origin.x + 50)
        #expect(host.frame.origin.y == original.origin.y - 30)
        #expect(fixture.app.windows.count == 1)
        controller.cancel()
        #expect(host.frame == original)
    }

    // MARK: Merge (TAB-018)

    @Test func releasingATornOutTabOverAnotherStripMergesItAtTheGap() async throws {
        let fixture = try await ChromeFixture.make()
        let (source, strip) = try await setUp(fixture, tabs: ["S1", "S2"])
        fixture.folders(["D1", "D2", "D3"])
        let target = try await fixture.openWindow(at: "D1", tabs: ["D2", "D3"])
        let targetStrip = fixture.makeStrip(target, width: 1000)
        targetStrip.window?.setFrameOrigin(NSPoint(x: 100, y: 600))
        let moved = source.tabs[1]
        var floating: NSWindow?
        strip.dragController.windowForModel = { model in
            if model === source { return strip.window }
            if model === target { return targetStrip.window }
            if floating == nil {
                floating = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
                floating?.isReleasedWhenClosed = false
            }
            return floating
        }
        strip.dragController.mergeCandidates = { _ in [targetStrip] }
        let controller = strip.dragController
        let start = try point(of: moved.id, in: strip)
        controller.begin(tabID: moved.id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x + 10, y: start.y - 80), time: 0.1)
        #expect(controller.session?.phase == .detached)
        let over = try point(of: target.tabs[1].id, in: targetStrip)
        controller.move(to: over, time: 0.2)
        #expect(targetStrip.externalGapIndex != nil)
        #expect(floating?.alphaValue == 0)
        let gap = try #require(targetStrip.externalGapIndex)
        controller.finish(at: over)
        #expect(target.tabs.contains { $0 === moved })
        #expect(target.tabs.firstIndex { $0 === moved } == gap)
        #expect(target.activeTab === moved)
        #expect(targetStrip.externalGapIndex == nil)
        try await eventuallyOnMain { fixture.app.windows.count == 2 }
        #expect(!fixture.app.windows.contains { $0 !== source && $0 !== target })
        floating?.close()
    }

    @Test func movingAwayFromTheTargetShowsTheFloatingWindowAgain() async throws {
        let fixture = try await ChromeFixture.make()
        let (source, strip) = try await setUp(fixture, tabs: ["M1", "M2"])
        fixture.folders(["N1"])
        let target = try await fixture.openWindow(at: "N1")
        let targetStrip = fixture.makeStrip(target, width: 1000)
        targetStrip.window?.setFrameOrigin(NSPoint(x: 100, y: 600))
        let floating = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        floating.isReleasedWhenClosed = false
        defer { floating.close() }
        strip.dragController.windowForModel = { model in model === source ? strip.window : (model === target ? targetStrip.window : floating) }
        strip.dragController.mergeCandidates = { _ in [targetStrip] }
        let controller = strip.dragController
        let start = try point(of: source.tabs[1].id, in: strip)
        controller.begin(tabID: source.tabs[1].id, screenPoint: start, pointInTab: NSPoint(x: 40, y: 16), onIcon: false, time: 0)
        controller.move(to: NSPoint(x: start.x, y: start.y - 80), time: 0.1)
        controller.move(to: try point(of: target.tabs[0].id, in: targetStrip), time: 0.2)
        #expect(floating.alphaValue == 0)
        controller.move(to: NSPoint(x: start.x, y: start.y - 300), time: 0.3)
        #expect(floating.alphaValue == 1)
        #expect(targetStrip.externalGapIndex == nil)
        controller.cancel()
    }

    // MARK: Folder-reference drags (TAB-082)

    @Test func proxyDragsOfferCopyAndLinkWithTheTabType() throws {
        let item = TabProxyDrag.pasteboardItem(url: URL(filePath: "/tmp/Folder", directoryHint: .isDirectory), tabID: UUID())
        #expect(item.types.contains(.fileURL))
        #expect(item.types.contains(.string))
        #expect(item.types.contains(DragPasteboard.tabType))
        #expect(item.string(forType: .string) == "/tmp/Folder/")
        #expect(TabProxyDragSource.operationMask == [.copy, .link])
        #expect(!TabProxyDragSource.operationMask.contains(.move))
        #expect(!TabProxyDragSource.operationMask.contains(.delete))
    }

    @Test func pressAndHoldOnTheIconArmsTheProxyDrag() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, strip) = try await setUp(fixture, tabs: ["H1", "H2"])
        let controller = strip.dragController
        controller.begin(tabID: window.tabs[0].id, screenPoint: .zero, pointInTab: NSPoint(x: 15, y: 16), onIcon: true, time: 10)
        controller.tick(time: 10.3)
        #expect(controller.session?.holdElapsed == false)
        controller.tick(time: 10.6)
        #expect(controller.session?.holdElapsed == true)
        controller.cancel()
    }
}
