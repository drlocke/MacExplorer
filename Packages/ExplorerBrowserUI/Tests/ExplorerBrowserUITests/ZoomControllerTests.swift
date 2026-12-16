import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEW-011, D-65: continuous icon zoom (⌘+ / ⌘−, ⌘0, ⌘-scroll wheel, pinch, the status-bar slider).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ZoomControllerTests {
    private func fixture(layout: ViewLayout = .mediumIcons, count: Int = 40, size: NSSize = NSSize(width: 900, height: 600)) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files((1...count).map { String(format: "item-%03d.txt", $0) }, in: "Documents")
        try await fixture.openGrid("Documents", layout: layout, size: size)
        fixture.focusGrid()
        return fixture
    }

    private func zoom(_ fixture: BrowserFixture, _ direction: ZoomDirection) async throws {
        let before = (fixture.tab.viewSettings.layout, fixture.tab.viewSettings.iconSize)
        fixture.controller?.zoom(direction)
        try await eventuallyOnMain("zoom \(direction)") {
            (fixture.tab.viewSettings.layout, fixture.tab.viewSettings.iconSize) != before
        }
        await fixture.settleGrid()
    }

    @Test func commandPlusStepsThroughTheTableAndMovesTheCheckedLayout() async throws {
        let fixture = try await fixture()
        var sizes: [Double] = []
        var checked: [ViewLayout] = []
        for _ in 0..<5 {
            try await zoom(fixture, .zoomIn)
            sizes.append(fixture.tab.viewSettings.iconSize)
            checked.append(fixture.tab.viewSettings.checkedLayout)
        }
        #expect(sizes == [56, 64, 72, 80, 96])
        #expect(checked == [.mediumIcons, .mediumIcons, .mediumIcons, .largeIcons, .largeIcons])
        #expect(fixture.grid?.presentation.iconSize == 96)
        #expect(fixture.gridView("item-001.txt")?.iconFrame.width == 96)
    }

    @Test func zoomingOutBelowSixteenWalksThroughListDetailsTilesAndContent() async throws {
        let fixture = try await fixture(layout: .smallIcons)
        var layouts: [ViewLayout] = []
        for _ in 0..<4 {
            try await zoom(fixture, .zoomOut)
            layouts.append(fixture.tab.viewSettings.layout)
        }
        #expect(layouts == [.list, .details, .tiles, .content])
        let controller = try #require(fixture.controller)
        #expect(!controller.canZoom(.zoomOut))
        #expect(!controller.canZoom(.actualSize))
        try await zoom(fixture, .zoomIn)
        #expect(fixture.tab.viewSettings.layout == .tiles)
        // At 256 pt zooming in is disabled.
        try await fixture.switchLayout(.extraLargeIcons)
        #expect(!controller.canZoom(.zoomIn))
        #expect(controller.canZoom(.zoomOut))
    }

    @Test func actualSizeRestoresThePresetOfTheCheckedLayout() async throws {
        let fixture = try await fixture()
        try await zoom(fixture, .zoomIn)
        try await zoom(fixture, .zoomIn)
        #expect(fixture.tab.viewSettings.iconSize == 64)
        let controller = try #require(fixture.controller)
        #expect(controller.canZoom(.actualSize))
        try await zoom(fixture, .actualSize)
        #expect(fixture.tab.viewSettings.iconSize == 48)
        #expect(!controller.canZoom(.actualSize))
        try await fixture.switchLayout(.list)
        #expect(!controller.canZoom(.actualSize))
    }

    @Test func wheelAndPinchDeltasAccumulateIntoSteps() {
        var performed: [ZoomDirection] = []
        let controller = ZoomController { direction, _ in performed.append(direction) }
        // A mouse wheel notch is one step; rolling away zooms in.
        #expect(controller.scrollSteps(physicalDelta: 1, isPrecise: false) == [.zoomIn])
        #expect(controller.scrollSteps(physicalDelta: -3, isPrecise: false) == [.zoomOut])
        // Trackpad deltas: one step per 10 points.
        #expect(controller.scrollSteps(physicalDelta: 6, isPrecise: true).isEmpty)
        #expect(controller.scrollSteps(physicalDelta: 6, isPrecise: true) == [.zoomIn])
        #expect(controller.scrollSteps(physicalDelta: 25, isPrecise: true) == [.zoomIn, .zoomIn])
        // Pinches: one step per 0.1 magnification.
        #expect(controller.magnificationSteps(0.05).isEmpty)
        #expect(controller.magnificationSteps(0.06) == [.zoomIn])
        #expect(controller.magnificationSteps(-0.25) == [.zoomOut, .zoomOut])
        #expect(performed.isEmpty)
    }

    @Test func commandScrollingZoomsAndKeepsTheItemUnderThePointer() async throws {
        let fixture = try await fixture(count: 400, size: NSSize(width: 800, height: 400))
        let grid = try #require(fixture.grid)
        fixture.controller?.reveal([fixture.rowID("item-200.txt")], selects: false, position: .centered)
        await fixture.settleGrid()
        let clip = try #require(fixture.collection.enclosingScrollView?.contentView)
        let frame = try #require(fixture.gridFrame("item-200.txt"))
        let point = NSPoint(x: frame.midX, y: frame.midY)
        let pointInViewport = NSPoint(x: point.x - clip.bounds.minX, y: point.y - clip.bounds.minY)
        let cgEvent = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: 1, wheel2: 0, wheel3: 0))
        cgEvent.flags = .maskCommand
        let event = try #require(NSEvent(cgEvent: cgEvent))
        fixture.collection.scrollWheel(with: event)
        try await eventuallyOnMain("zoomed") { fixture.tab.viewSettings.iconSize != 48 }
        await fixture.settleGrid()
        #expect(grid.zoomGestures.performedSteps.count == 1)
        let after = try #require(fixture.gridFrame("item-200.txt"))
        let underPointer = NSPoint(x: clip.bounds.minX + pointInViewport.x, y: clip.bounds.minY + pointInViewport.y)
        // The same item is under the pointer, give or take one cell.
        #expect(after.insetBy(dx: -after.width, dy: -after.height).contains(underPointer))
    }

    @Test func theStatusBarSliderSetsTheSizeAndItsBand() async throws {
        let fixture = try await fixture()
        let controller = try #require(fixture.controller)
        controller.setIconSize(256)
        try await eventuallyOnMain { fixture.tab.viewSettings.iconSize == 256 }
        #expect(fixture.tab.viewSettings.layout == .extraLargeIcons)
        controller.setIconSize(20)
        try await eventuallyOnMain { fixture.tab.viewSettings.iconSize == 20 }
        #expect(fixture.tab.viewSettings.checkedLayout == .smallIcons)
        controller.setIconSize(1_000)
        try await eventuallyOnMain { fixture.tab.viewSettings.iconSize == 256 }
        #expect(controller.iconSize == 256)
    }
}
