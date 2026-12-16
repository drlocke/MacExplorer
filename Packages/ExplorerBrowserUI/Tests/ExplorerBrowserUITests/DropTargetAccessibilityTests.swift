import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// A11Y-G062: Voice Control's "Drag <file> to <folder>" finds the folder of the item list by its
/// input label ("Documents") and drops at the element's frame: every folder element of Details
/// and the icon layouts exposes its name as an input label and a frame that matches what is
/// drawn, and that frame accepts the drop as the folder (not the tab's folder).
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DropTargetAccessibilityTests {
    @Test func detailsFolderRowsExposeTheirNameAndFrameForVoiceControlDrags() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Projects", "Archive"], in: "Documents")
        fixture.files(["a.txt"], in: "Documents")
        let controller = try await fixture.open("Documents")
        let id = fixture.rowID("Projects")
        let cell = try #require(controller.accessibilityElement(for: id) as? NameCellView)
        #expect(cell.accessibilityUserInputLabels()?.first == "Projects")
        let rowIndex = try #require(fixture.details?.tree.firstRow(of: id))
        let rowRect = fixture.outline.rect(ofRow: rowIndex)
        let cellOnScreen = NSAccessibility.screenRect(fromView: cell, rect: cell.bounds)
        let rowOnScreen = NSAccessibility.screenRect(fromView: fixture.outline, rect: rowRect)
        #expect(cellOnScreen.intersects(rowOnScreen))
        #expect(abs(cell.accessibilityFrame().midY - rowOnScreen.midY) <= 1)
        // A drop at the element's centre goes into the folder.
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/x.txt")],
                                    location: fixture.outline.convert(NSPoint(x: rowRect.midX, y: rowRect.midY), to: nil), window: fixture.hostWindow)
        defer { info.release() }
        let target = try #require(fixture.details).dropTarget(for: info, at: NSPoint(x: rowRect.midX, y: rowRect.midY))
        #expect(target.proposal.highlight == .item(id))
    }

    @Test func iconLayoutFoldersExposeTheirNameAndDrawnFrame() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Projects"], in: "Documents")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let id = fixture.rowID("Projects")
        let element = try #require(fixture.controller?.accessibilityElement(for: id) as? GridItemElement)
        #expect(element.accessibilityUserInputLabels()?.first == "Projects")
        let view = try #require(fixture.gridView("Projects"))
        let drawn = NSAccessibility.screenRect(fromView: view, rect: view.bounds)
        let frame = element.accessibilityFrame()
        #expect(abs(frame.minX - drawn.minX) <= 1 && abs(frame.minY - drawn.minY) <= 1)
        #expect(abs(frame.width - drawn.width) <= 1 && abs(frame.height - drawn.height) <= 1)
        // The grid's drop target at that point is the folder.
        let center = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: fixture.collection)
        #expect(fixture.grid?.dropItem(at: center)?.id == id)
    }
}
