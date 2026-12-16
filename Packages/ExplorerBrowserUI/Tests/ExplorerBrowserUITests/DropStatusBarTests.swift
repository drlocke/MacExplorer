import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// Records the drop status reports of the item views.
@MainActor
final class DropStatusRecorder {
    private(set) var reports: [(text: String?, windowID: UUID?)] = []
    var last: (text: String?, windowID: UUID?)? { reports.last }

    func install(in environment: BrowserEnvironment) {
        environment.dropStatusChanged = { [weak self] text, windowID in self?.reports.append((text, windowID)) }
    }
}

/// OPS-024: drags over the content area report the same text as the drop-description HUD to the
/// window's status bar, and clear it when they leave.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DropStatusBarTests {
    @Test func theStatusBarShowsTheContentAreasDropDescription() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Invoices"], in: "Documents")
        fixture.files(["notes.txt"], in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.open("Documents")
        let recorder = DropStatusRecorder()
        recorder.install(in: fixture.environment)
        let details = try #require(fixture.details)
        let outline = fixture.outline
        func point(_ name: String) throws -> NSPoint {
            let row = try #require(details.tree.firstRow(of: fixture.rowID(name)))
            return outline.convert(NSPoint(x: 40, y: outline.rect(ofRow: row).midY), to: nil)
        }
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], location: try point("Invoices"), window: fixture.hostWindow)
        defer { info.release() }
        _ = outline.draggingEntered(info)
        _ = details.outlineView(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)

        // Over a folder: "Move to “Invoices”", the HUD's text, for this window.
        let hud = try #require(fixture.context.dropTarget.currentProposal?.description)
        #expect(hud == DropDescription(operation: .move, destinationName: "Invoices"))
        #expect(recorder.last?.text == hud.text)
        #expect(recorder.last?.windowID == fixture.window?.id)
        LocalizationOverride.$language.withValue("en") { #expect(hud.text == "Move to “Invoices”") }
        LocalizationOverride.$language.withValue("de") { #expect(hud.text == "Nach „Invoices“ verschieben") }

        // Over a file the folder itself takes the drop; the status bar follows.
        info.location = try point("notes.txt")
        _ = details.outlineView(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        let background = try #require(fixture.context.dropTarget.currentProposal?.description)
        #expect(background.destinationName != "Invoices")
        #expect(recorder.last?.text == background.text)

        // Leaving the view clears it.
        outline.draggingExited(info)
        #expect(recorder.last?.text == nil)
        #expect(recorder.last?.windowID == nil)

        // Without drop descriptions the status bar stays empty too.
        try await fixture.set(false, for: AppSettings.Keys.filesDragShowDropDescription)
        let count = recorder.reports.count
        info.location = try point("Invoices")
        _ = outline.draggingEntered(info)
        _ = details.outlineView(outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(recorder.reports.count == count, "no text is reported")
        outline.draggingExited(info)
    }

    @Test func iconLayoutsReportTheDescriptionAndARefusedDropClearsIt() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Invoices"], in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.openGrid("Documents", layout: .largeIcons)
        let recorder = DropStatusRecorder()
        recorder.install(in: fixture.environment)
        let folderPoint = fixture.collection.convert(try #require(fixture.gridIconPoint("Invoices")), to: nil)
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], location: folderPoint, window: fixture.hostWindow)
        defer { info.release() }
        _ = fixture.collection.draggingEntered(info)
        #expect(recorder.last?.text == DropDescription(operation: .move, destinationName: "Invoices").text)
        // Dropping the folder onto itself is refused: no text.
        let own = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Documents/Invoices", directoryHint: .isDirectory)], location: folderPoint,
                                   window: fixture.hostWindow)
        defer { own.release() }
        _ = fixture.collection.draggingUpdated(own)
        #expect(recorder.last?.text == nil)
        fixture.collection.draggingExited(own)
        #expect(recorder.last?.text == nil)
    }
}
