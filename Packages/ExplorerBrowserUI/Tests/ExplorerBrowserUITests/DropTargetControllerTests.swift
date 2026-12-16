import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// OPS-026, OPS-031, OPS-032, VIEW-145, OPS-034 … OPS-037: drop targets and drag sources.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct DropTargetControllerTests {
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Invoices"], in: "Documents")
        fixture.files(["notes.txt", "a.zip"], in: "Documents")
        fixture.fileSystem.addFile(fixture.home + "/Documents/TextEdit.app", kind: .package)
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.open("Documents")
        return fixture
    }

    private func item(_ fixture: BrowserFixture, _ name: String) throws -> FileItem {
        try #require(fixture.tab.contents.item(withID: fixture.rowID(name)))
    }

    @Test func aFolderItemTakesTheDropAndFilesAndEmptySpaceFallBackToTheFolder() async throws {
        let fixture = try await fixture()
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], window: fixture.hostWindow)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let onFolder = target.proposal(for: info, over: try item(fixture, "Invoices"), modifierFlags: [])
        #expect(onFolder.highlight == .item(fixture.rowID("Invoices")))
        guard case .transfer(_, let destination, let name) = onFolder.action else { Issue.record("no transfer"); return }
        #expect(destination.lastPathComponent == "Invoices")
        #expect(name == "Invoices")
        let onFile = target.proposal(for: info, over: try item(fixture, "notes.txt"), modifierFlags: [])
        #expect(onFile.highlight == .background)
        let onEmpty = target.proposal(for: info, over: nil, modifierFlags: [])
        #expect(onEmpty.highlight == .background)
        guard case .transfer(_, let folder, _) = onEmpty.action else { Issue.record("no transfer"); return }
        #expect(folder.browserPath == fixture.home + "/Documents")
        // A ZIP archive takes the drop itself (OPS-032).
        #expect(target.proposal(for: info, over: try item(fixture, "a.zip"), modifierFlags: []).highlight == .item(fixture.rowID("a.zip")))
    }

    @Test func theOperationFollowsTheVolumeRuleAndTheModifiersAndTheCaptionMatches() async throws {
        let fixture = try await fixture()
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], window: fixture.hostWindow)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let invoices = try item(fixture, "Invoices")
        let plain = target.proposal(for: info, over: invoices, modifierFlags: [])
        #expect(plain.operation == .move)
        #expect(plain.description?.operation == .move)
        let copy = target.proposal(for: info, over: invoices, modifierFlags: .option)
        #expect(copy.operation == .copy)
        let alias = target.proposal(for: info, over: invoices, modifierFlags: [.option, .command])
        #expect(alias.operation == .link)
        LocalizationOverride.$language.withValue("en") {
            #expect(plain.description?.text == DropDescription(operation: .move, destinationName: "Invoices").text)
        }
        let other = FakeDraggingInfo(urls: [URL(filePath: "/Volumes/USB/photo.jpg")], window: fixture.hostWindow)
        defer { other.release() }
        #expect(target.proposal(for: other, over: invoices, modifierFlags: []).operation == .copy)
    }

    @Test func applicationsOpenTheItemsWhenTheyCanAndOptionCommandForcesIt() async throws {
        let fixture = try await fixture()
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], window: fixture.hostWindow)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let app = try item(fixture, "TextEdit.app")
        fixture.dropValidator.accepts = true
        let accepted = target.proposal(for: info, over: app, modifierFlags: [])
        #expect(accepted.highlight == .item(app.id))
        #expect(accepted.description?.operation == .openWith(applicationName: "TextEdit.app"))
        fixture.dropValidator.accepts = false
        #expect(target.proposal(for: info, over: app, modifierFlags: []).highlight == .background)
        #expect(target.proposal(for: info, over: app, modifierFlags: [.option, .command]).highlight == .item(app.id))
    }

    @Test func droppingAnItemOntoItselfIsRefused() async throws {
        let fixture = try await fixture()
        let invoices = try item(fixture, "Invoices")
        let info = FakeDraggingInfo(urls: [invoices.url], window: fixture.hostWindow)
        defer { info.release() }
        OwnDragRegistry.register(OwnDrag(items: [invoices], isSecondaryButton: false, sourceTabID: fixture.tab.id), sequenceNumber: info.sequence)
        defer { OwnDragRegistry.remove(sequenceNumber: info.sequence) }
        let proposal = fixture.context.dropTarget.proposal(for: info, over: invoices, modifierFlags: [])
        #expect(proposal.highlight == .none)
        #expect(proposal.operation.isEmpty)
    }

    @Test func aDropSubmitsTheTransferIntoTheTarget() async throws {
        let fixture = try await fixture()
        let source = URL(filePath: fixture.home + "/Downloads/dragged.txt")
        let info = FakeDraggingInfo(urls: [source], window: fixture.hostWindow)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let proposal = target.proposal(for: info, over: try item(fixture, "Invoices"), modifierFlags: [])
        #expect(target.perform(proposal, info: info, at: .zero, in: fixture.outline))
        try await eventuallyOnMain { !fixture.fakes.runner.submittedJobs.isEmpty }
        #expect(target.performedDrops == 1)
    }

    @Test func theOutlineHighlightsTheDropRowAndTheWholeViewForBackgroundDrops() async throws {
        let fixture = try await fixture()
        let details = try #require(fixture.details)
        let row = try #require(details.tree.firstRow(of: fixture.rowID("Invoices")))
        let rect = fixture.outline.rect(ofRow: row)
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")],
                                    location: fixture.outline.convert(NSPoint(x: 20, y: rect.midY), to: nil), window: fixture.hostWindow)
        defer { info.release() }
        let operation = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(operation == .move)
        #expect(details.dropTargetRow == row)
        #expect((fixture.outline.rowView(atRow: row, makeIfNecessary: false) as? DetailsRowView)?.isDropTarget == true)
        info.location = fixture.outline.convert(NSPoint(x: 20, y: fixture.outline.rect(ofRow: fixture.outline.numberOfRows - 1).maxY + 50), to: nil)
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(details.dropTargetRow == -1)
        fixture.outline.draggingExited(info)
        #expect(details.dropTargetRow == nil)
        #expect(fixture.context.dropTarget.currentProposal == nil)
    }

    @Test func dragSourcesOfferEveryOperationInsideAndTheSystemSetOutside() {
        #expect(DragSourceController.sourceMask(for: .withinApplication) == .every)
        #expect(DragSourceController.sourceMask(for: .outsideApplication) == [.copy, .move, .link, .generic, .delete])
    }

    @Test func draggedItemsBecomeOneFileURLWriterEach() async throws {
        let fixture = try await fixture()
        let items = [try item(fixture, "notes.txt"), try item(fixture, "Invoices")]
        let draggingItems = fixture.context.dragSource.draggingItems(for: items, in: fixture.outline, iconFrame: { _ in NSRect(x: 0, y: 0, width: 16, height: 16) },
                                                                     image: { _ in NSImage(size: NSSize(width: 16, height: 16)) })
        #expect(draggingItems.count == 2)
        let urls = fixture.context.dragSource.lastWriters.compactMap { $0 as? NSURL }.map { ($0 as URL).lastPathComponent }
        #expect(urls == ["notes.txt", "Invoices"])
    }

    @Test func theDragThresholdIsFourPoints() {
        #expect(!InteractionTiming.exceedsDragThreshold(from: .zero, to: NSPoint(x: 3, y: 0)))
        #expect(InteractionTiming.exceedsDragThreshold(from: .zero, to: NSPoint(x: 4, y: 0)))
        #expect(InteractionTiming.exceedsDragThreshold(from: .zero, to: NSPoint(x: 3, y: 3)))
    }
}
