import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// NAV-G014: moving a drag from one folder to another restarts the spring-loading delay, in the
/// Details view and in the icon layouts; resting on the same folder does not.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct SpringRestartTests {
    @Test func movingBetweenTwoDetailsRowsRestartsTheSpringDelay() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Alpha", "Beta"], in: "Documents")
        fixture.files(["notes.txt"], in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.open("Documents")
        let details = try #require(fixture.details)
        let outline = fixture.outline
        func point(_ name: String) throws -> NSPoint {
            let row = try #require(details.tree.firstRow(of: fixture.rowID(name)))
            let rect = outline.rect(ofRow: row)
            return outline.convert(NSPoint(x: 40, y: rect.midY), to: nil)
        }
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], location: try point("Alpha"), window: fixture.hostWindow)
        defer { info.release() }
        func hover(_ name: String) throws {
            info.location = try point(name)
            _ = details.outlineView(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        }

        _ = outline.draggingEntered(info)
        try hover("Alpha")
        #expect(outline.hoveredDropNode.flatMap { details.tree.item(of: $0) }?.name == "Alpha")
        let entered = info.springResets
        #expect(entered >= 1, "entering a folder row starts the delay")

        // Resting on the same row keeps the running delay.
        try hover("Alpha")
        try hover("Alpha")
        #expect(info.springResets == entered)

        // Every move to another folder row restarts it.
        try hover("Beta")
        #expect(outline.hoveredDropNode.flatMap { details.tree.item(of: $0) }?.name == "Beta")
        #expect(info.springResets == entered + 1)
        try hover("Alpha")
        #expect(info.springResets == entered + 2)

        // Over a file the folder itself is the target: nothing springs, and the next folder row
        // starts a fresh delay again.
        try hover("notes.txt")
        #expect(outline.hoveredDropNode == nil)
        let afterFile = info.springResets
        try hover("Beta")
        #expect(info.springResets == afterFile + 1)
        outline.draggingExited(info)
        #expect(outline.hoveredDropNode == nil)
    }

    @Test func movingBetweenTwoIconsRestartsTheSpringDelay() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Alpha", "Beta"], in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let collection = fixture.collection
        func point(_ name: String) throws -> NSPoint {
            collection.convert(try #require(fixture.gridIconPoint(name)), to: nil)
        }
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], location: try point("Alpha"), window: fixture.hostWindow)
        defer { info.release() }
        _ = collection.draggingEntered(info)
        #expect(collection.hoveredDropItem == fixture.rowID("Alpha"))
        let entered = info.springResets
        _ = collection.draggingUpdated(info)
        #expect(info.springResets == entered)
        info.location = try point("Beta")
        _ = collection.draggingUpdated(info)
        #expect(collection.hoveredDropItem == fixture.rowID("Beta"))
        #expect(info.springResets == entered + 1)
        info.location = try point("Alpha")
        _ = collection.draggingUpdated(info)
        #expect(info.springResets == entered + 2)
        collection.draggingExited(info)
    }
}
