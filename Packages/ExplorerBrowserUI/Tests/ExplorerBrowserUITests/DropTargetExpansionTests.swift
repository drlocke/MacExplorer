import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// VIEWS-G236 (drops onto expanded rows), OPS-026 (aliases and links to folders), OPS-032
/// (drops onto archives), VIEW-145 (the drop description in both languages).
extension DropTargetControllerTests {
    private static func expandedFixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["A", "B", "C"], in: "Documents")
        fixture.folders(["Inner"], in: "Documents/A")
        fixture.files(["x.txt", "y.txt"], in: "Documents/A")
        fixture.files(["c.txt"], in: "Documents/C")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.open("Documents")
        fixture.tab.inlineExpansion.expand([fixture.id("Documents/A")])
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) { fixture.details?.tree.firstRow(of: fixture.id("Documents/A/x.txt")) != nil }
        await fixture.settle()
        return fixture
    }

    private func dragInfo(_ fixture: BrowserFixture, over relativePath: String) throws -> FakeDraggingInfo {
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.id(relativePath)))
        let rect = fixture.outline.rect(ofRow: row)
        return FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")],
                                location: fixture.outline.convert(NSPoint(x: 60, y: rect.midY), to: nil), window: fixture.hostWindow)
    }

    private func move(_ info: FakeDraggingInfo, over relativePath: String, in fixture: BrowserFixture) throws {
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.id(relativePath)))
        info.location = fixture.outline.convert(NSPoint(x: 60, y: fixture.outline.rect(ofRow: row).midY), to: nil)
    }

    @Test func aDropOnAChildFolderRowGoesIntoThatFolder() async throws {
        let fixture = try await Self.expandedFixture()
        let details = try #require(fixture.details)
        let info = try dragInfo(fixture, over: "Documents/A/Inner")
        defer { info.release() }
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        let target = details.dropTarget(for: info, at: fixture.outline.convert(info.location, from: nil))
        #expect(target.proposal.highlight == .item(fixture.id("Documents/A/Inner")))
        guard case .transfer(_, let destination, _) = target.proposal.action else { Issue.record("no transfer"); return }
        #expect(destination.browserPath == fixture.home + "/Documents/A/Inner")
        #expect(details.dropTargetRow == details.tree.firstRow(of: fixture.id("Documents/A/Inner")))
        #expect(details.outlineView(fixture.outline, acceptDrop: info, item: nil, childIndex: -1))
        try await eventuallyOnMain { !fixture.fakes.runner.submittedJobs.isEmpty }
    }

    @Test func aDropOnAChildFileRowGoesIntoItsFolderAndHighlightsTheFolderWithItsChildren() async throws {
        let fixture = try await Self.expandedFixture()
        let details = try #require(fixture.details)
        let info = try dragInfo(fixture, over: "Documents/A/x.txt")
        defer { info.release() }
        let operation = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(operation == .move)
        let folderRow = try #require(details.tree.firstRow(of: fixture.id("Documents/A")))
        let lastChild = try #require(details.tree.firstRow(of: fixture.id("Documents/A/y.txt")))
        #expect(details.dropTargetRow == folderRow)
        #expect(details.dropTargetBlock == folderRow...lastChild)
        for row in folderRow...lastChild {
            #expect((fixture.outline.rowView(atRow: row, makeIfNecessary: false) as? DetailsRowView)?.isDropTarget == true)
        }
        let outside = try #require(details.tree.firstRow(of: fixture.id("Documents/B")))
        #expect((fixture.outline.rowView(atRow: outside, makeIfNecessary: false) as? DetailsRowView)?.isDropTarget == false)
        #expect(fixture.outline.showsBackgroundDropHighlight == false)
        let target = details.dropTarget(for: info, at: fixture.outline.convert(info.location, from: nil))
        guard case .transfer(_, let destination, let name) = target.proposal.action else { Issue.record("no transfer"); return }
        #expect(destination.browserPath == fixture.home + "/Documents/A")
        #expect(name == "A")
        // A root-level file still targets the tab's folder with the whole-view highlight.
        try move(info, over: "Documents/B", in: fixture)
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(details.dropTargetRow == outside)
        fixture.outline.draggingExited(info)
        #expect(details.dropTargetRow == nil)
        #expect(details.dropTargetBlock == nil)
    }

    @Test func aCollapsedFolderRowExpandsWhileTheDragRestsAndCollapsesWhenItLeaves() async throws {
        let fixture = try await Self.expandedFixture()
        let details = try #require(fixture.details)
        let info = try dragInfo(fixture, over: "Documents/C")
        defer { info.release() }
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(fixture.outline.hoveredDropNode?.itemID == fixture.id("Documents/C"))
        // The expansion springs even with "Open folders while dragging over them" off.
        #expect(!fixture.app.settings[AppSettings.Keys.filesDragSpringLoadedFolders])
        let options = fixture.outline.springLoadingEntered(info)
        #expect(options.contains(.enabled))
        fixture.outline.springLoadingActivated(true, draggingInfo: info)
        try await eventuallyOnMain(timeout: BrowserFixture.loadTimeout) { details.tree.firstRow(of: fixture.id("Documents/C/c.txt")) != nil }
        #expect(fixture.tab.expandedFolders.contains(fixture.id("Documents/C")))
        #expect(details.dragExpandedFolders == [fixture.id("Documents/C")])
        #expect(fixture.tab.location == fixture.location("Documents"))
        // Inside its block it stays open.
        try move(info, over: "Documents/C/c.txt", in: fixture)
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        #expect(fixture.tab.expandedFolders.contains(fixture.id("Documents/C")))
        // Leaving it collapses it again; the folder the user expanded stays.
        try move(info, over: "Documents/B", in: fixture)
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        try await eventuallyOnMain { details.tree.firstRow(of: fixture.id("Documents/C/c.txt")) == nil }
        #expect(fixture.tab.expandedFolders == [fixture.id("Documents/A")])
        // A drag that ends elsewhere collapses what it expanded.
        try move(info, over: "Documents/C", in: fixture)
        _ = details.outlineView(fixture.outline, validateDrop: info, proposedItem: nil, proposedChildIndex: -1)
        fixture.outline.springLoadingActivated(true, draggingInfo: info)
        try await eventuallyOnMain { fixture.tab.expandedFolders.contains(fixture.id("Documents/C")) }
        fixture.outline.draggingEnded(info)
        try await eventuallyOnMain { !fixture.tab.expandedFolders.contains(fixture.id("Documents/C")) }
    }

    @Test func aliasesAndSymbolicLinksToFoldersActAsTheFolderAndPackagesAsFiles() async throws {
        let fixture = try await BrowserFixture.make()
        let target = URL(filePath: fixture.home + "/Documents/Target", directoryHint: .isDirectory)
        fixture.folders(["Target"], in: "Documents")
        var alias = fixture.fileSystem.addFile(fixture.home + "/Documents/Target alias", kind: .alias, flags: [.linkTargetIsDirectory])
        alias.linkTarget = target
        fixture.fileSystem.add(alias)
        var link = fixture.fileSystem.addFile(fixture.home + "/Documents/Target link", kind: .symlink, flags: [.linkTargetIsDirectory])
        link.linkTarget = target
        fixture.fileSystem.add(link)
        fixture.fileSystem.addFile(fixture.home + "/Documents/Notes.rtfd", kind: .package)
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.open("Documents")
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/dragged.txt")], window: fixture.hostWindow)
        defer { info.release() }
        let controller = fixture.context.dropTarget
        let aliasItem = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/Target alias")))
        let linkItem = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/Target link")))
        let packageItem = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/Notes.rtfd")))
        let onAlias = controller.proposal(for: info, over: aliasItem, modifierFlags: [])
        #expect(onAlias.highlight == .item(fixture.id("Documents/Target alias")))
        guard case .transfer(_, let aliasDestination, _) = onAlias.action else { Issue.record("no transfer"); return }
        #expect(aliasDestination.browserPath == target.browserPath)
        let onLink = controller.proposal(for: info, over: linkItem, modifierFlags: [])
        #expect(onLink.highlight == .item(fixture.id("Documents/Target link")))
        guard case .transfer(_, let linkDestination, _) = onLink.action else { Issue.record("no transfer"); return }
        // A symbolic link drops into its resolved folder, like an alias (OPS-039).
        #expect(linkDestination.browserPath == target.browserPath)
        #expect(ItemFacts.dropFolderURL(of: link)?.browserPath == target.browserPath)
        let onPackage = controller.proposal(for: info, over: packageItem, modifierFlags: [])
        #expect(onPackage.highlight == .background)
    }

    // MARK: OPS-039, OPS-022

    @Test func aFolderDraggedOntoALinkToItsOwnSubfolderIsRefusedWhileItHovers() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["A", "Other"], in: "Documents")
        fixture.folders(["B"], in: "Documents/A")
        var link = fixture.fileSystem.addFile(fixture.home + "/Documents/B link", kind: .symlink, flags: [.linkTargetIsDirectory])
        link.linkTarget = URL(filePath: fixture.home + "/Documents/A/B", directoryHint: .isDirectory)
        fixture.fileSystem.add(link)
        try await fixture.open("Documents")
        let controller = fixture.context.dropTarget
        let linkItem = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/B link")))

        // Another app's file URL of folder A has no trailing slash; it still counts as the folder
        // that contains the link's target, so nothing is highlighted, badged or accepted.
        let fromOtherApp = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Documents/A")], window: fixture.hostWindow)
        defer { fromOtherApp.release() }
        let refused = controller.proposal(for: fromOtherApp, over: linkItem, modifierFlags: [])
        #expect(refused.highlight == .none)
        #expect(refused.operation.isEmpty)
        #expect(refused.description == nil)

        // MacExplorer's own drag of folder A is refused the same way.
        let own = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Documents/A", directoryHint: .isDirectory)], window: fixture.hostWindow)
        defer { own.release() }
        let folderA = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/A")))
        OwnDragRegistry.register(OwnDrag(items: [folderA], isSecondaryButton: false, sourceTabID: fixture.tab.id), sequenceNumber: own.sequence)
        defer { OwnDragRegistry.remove(sequenceNumber: own.sequence) }
        #expect(controller.proposal(for: own, over: linkItem, modifierFlags: []).highlight == .none)

        // Another folder drops into the link's target folder.
        let other = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Documents/Other")], window: fixture.hostWindow)
        defer { other.release() }
        let accepted = controller.proposal(for: other, over: linkItem, modifierFlags: [])
        #expect(accepted.highlight == .item(linkItem.id))
        guard case .transfer(_, let destination, _) = accepted.action else { Issue.record("no transfer"); return }
        #expect(destination.browserPath == fixture.home + "/Documents/A/B")
    }

    @Test func theSameVolumeRuleUsesTheModelsVolumeKey() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Target"], in: "Documents")
        try await fixture.open("Documents")
        let controller = fixture.context.dropTarget
        // The startup disk's System and Data volumes are one volume (firmlinks).
        #expect(controller.volumeID(of: URL(filePath: "/System/Volumes/Data/Users/alex/a")) == controller.volumeID(of: URL(filePath: "/Users/alex/b")))
        #expect(controller.volumeID(of: URL(filePath: "/Volumes/Stick/a")) == "/Volumes/Stick")
        let url = URL(filePath: fixture.home + "/Documents/Target")
        #expect(controller.volumeID(of: url) == fixture.app.dragPasteboard.volumeKey(for: url))
    }

    @Test func zipArchivesTakeDroppedFilesAsEntriesAndOtherArchivesRefuse() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.zip", "b.7z", "c.tar"], in: "Documents")
        fixture.files(["b.txt"], in: "Downloads")
        try await fixture.open("Documents")
        let source = URL(filePath: fixture.home + "/Downloads/b.txt")
        let info = FakeDraggingInfo(urls: [source], window: fixture.hostWindow)
        defer { info.release() }
        let controller = fixture.context.dropTarget
        let zip = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/a.zip")))
        let proposal = controller.proposal(for: info, over: zip, modifierFlags: [])
        #expect(proposal.highlight == .item(zip.id))
        #expect(proposal.operation == .copy)
        // Copy, whatever the modifiers.
        #expect(controller.proposal(for: info, over: zip, modifierFlags: .command).operation == .copy)
        LocalizationOverride.$language.withValue("en") { #expect(proposal.description?.text == "Copy to “a.zip”") }
        guard case .addToArchive(let archive, _) = proposal.action else { Issue.record("no archive drop"); return }
        #expect(archive.lastPathComponent == "a.zip")
        #expect(proposal.hoverHint == nil)
        for name in ["b.7z", "c.tar"] {
            let other = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/" + name)))
            let refused = controller.proposal(for: info, over: other, modifierFlags: [])
            #expect(refused.highlight == .none, "\(name)")
            #expect(refused.operation.isEmpty)
        }
        // Performing submits one archive update with the dropped file.
        #expect(controller.perform(proposal, info: info, at: .zero, in: fixture.outline))
        try await eventuallyOnMain {
            fixture.fakes.jobs.intents.contains { intent in
                if case .addToArchive(let archive, let items, let inner) = intent {
                    return archive.lastPathComponent == "a.zip" && items == [source] && inner.isEmpty
                }
                return false
            }
        }
    }

    /// DEV-079: a drop onto an archive MacExplorer only reads, or into one it browses, is refused
    /// with "Items can only be added to ZIP archives." in the status bar; ZIP archives and other
    /// refusals say nothing.
    @Test func readOnlyArchivesRefuseDropsWithTheOnlyZipMessage() async throws {
        let fixture = try await BrowserFixture.make()
        fixture.files(["a.zip", "b.7z", "c.tar.gz"], in: "Documents")
        fixture.files(["b.txt"], in: "Downloads")
        try await fixture.open("Documents")
        let recorder = DropStatusRecorder()
        recorder.install(in: fixture.environment)
        let info = FakeDraggingInfo(urls: [URL(filePath: fixture.home + "/Downloads/b.txt")], window: fixture.hostWindow)
        defer { info.release() }
        let controller = fixture.context.dropTarget
        let english = "Items can only be added to ZIP archives."
        let german = "Objekte können nur zu ZIP-Archiven hinzugefügt werden."
        for name in ["b.7z", "c.tar.gz"] {
            let archive = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/" + name)))
            // The hint is resolved when the proposal is made (in the UI language).
            let refused = LocalizationOverride.$language.withValue("en") { controller.proposal(for: info, over: archive, modifierFlags: []) }
            guard case .refused = refused.action else { Issue.record("\(name) takes the drop"); continue }
            #expect(refused.hoverHint == english, "\(name)")
            controller.update(refused)
            #expect(recorder.last?.text == refused.hoverHint, "the status bar shows why (\(name))")
            #expect(recorder.last?.windowID == fixture.window?.id)
            #expect(!controller.perform(refused, info: info, at: .zero, in: fixture.outline), "nothing is dropped")
        }
        LocalizationOverride.$language.withValue("de") {
            #expect(DropPolicy.archiveDropRefusal(for: URL(filePath: "/x/b.7z")) == german)
        }
        let zip = try #require(fixture.tab.contents.item(withID: fixture.id("Documents/a.zip")))
        #expect(controller.proposal(for: info, over: zip, modifierFlags: []).hoverHint == nil)
        #expect(DropPolicy.archiveDropRefusal(for: URL(filePath: "/x/a.zip")) == nil)
        #expect(DropPolicy.archiveDropRefusal(for: URL(filePath: "/x/notes.txt")) == nil)
        controller.dragExited()
        #expect(recorder.last?.text == nil)

        // Inside a browsed 7z archive the background refuses with the same message; inside a ZIP
        // archive the refusal stays silent.
        try await fixture.open(location: .archive(archiveURL: URL(filePath: fixture.home + "/Documents/b.7z"), innerPath: ""))
        let target = fixture.context.dropTarget
        let inSevenZip = LocalizationOverride.$language.withValue("en") { target.proposal(for: info, over: nil, modifierFlags: []) }
        guard case .refused = inSevenZip.action else { Issue.record("the 7z archive takes the drop"); return }
        #expect(inSevenZip.hoverHint == english)
        try await fixture.open(location: .archive(archiveURL: URL(filePath: fixture.home + "/Documents/a.zip"), innerPath: ""))
        #expect(fixture.context.dropTarget.proposal(for: info, over: nil, modifierFlags: []).hoverHint == nil)
    }

    @Test func theDropDescriptionUsesTheWindowsWordOrderInGerman() {
        LocalizationOverride.$language.withValue("de") {
            #expect(DropDescription(operation: .move, destinationName: "Dokumente").text == "Nach „Dokumente“ verschieben")
            #expect(DropDescription(operation: .copy, destinationName: "Dokumente").text == "Nach „Dokumente“ kopieren")
            #expect(DropDescription(operation: .createAlias, destinationName: "Dokumente").text == "Alias in „Dokumente“ erstellen")
        }
        LocalizationOverride.$language.withValue("en") {
            #expect(DropDescription(operation: .move, destinationName: "Documents").text == "Move to “Documents”")
            #expect(DropDescription(operation: .copy, destinationName: "Documents").text == "Copy to “Documents”")
        }
    }
}
