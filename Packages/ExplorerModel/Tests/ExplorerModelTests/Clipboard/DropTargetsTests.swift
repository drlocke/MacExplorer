import AppKit
import ExplorerCore
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// The shared drop logic every drop target uses (OPS-022 … OPS-039, OPS-025, OPS-032,
/// A11Y-G111): public decisions, sources and targets, secondary-button drags and ZIP drops.
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct DropTargetsTests {
    @Test func decisionsAreConstructibleAndReportTheirCursor() {
        let copy = DropDecision(operation: .copy)
        #expect(!copy.showsMenu && !copy.needsDropBoxWarning && !copy.isRefused)
        #expect(copy.cursorOperation == .copy)
        #expect(DropDecision.refused.isRefused && DropDecision.refused.cursorOperation == [])
        let asking = DropDecision(operation: .none, showsMenu: true)
        #expect(!asking.isRefused, "the drop menu decides")
        #expect(asking.cursorOperation == .copy)
        let tag = DropDecision(operation: .addTag(TagRef(name: "Red", color: .red)))
        #expect(tag.cursorOperation == .generic, "tagging shows no + badge")
    }

    @Test func sourcesKnowFoldersFromPathsAndTheirVolumes() async throws {
        let fixture = try await ModelFixture.make()
        let drag = fixture.app.dragPasteboard
        let target = drag.dropTarget(forFolder: fixture.url("Documents/Inner"))
        let parent = URL(filePath: fixture.home + "/Documents")
        let file = fixture.url("notes.txt")
        let sources = drag.dropSources(for: [parent, file], target: target)
        #expect(sources[0].isFolder, "a URL that contains the target is a folder even without a trailing slash")
        #expect(!sources[1].isFolder)
        #expect(sources.allSatisfy { $0.volumeID == "/" })
        #expect(drag.volumeKey(for: URL(filePath: "/Volumes/Stick/a.txt")) == "/Volumes/Stick")
        let decision = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: target, sourceMask: .every, modifierFlags: [],
                                     sources: sources)
        #expect(decision.isRefused, "a folder cannot be dropped into itself")
    }

    /// OPS-002: search results list items of every volume. Dragging items of a read-only
    /// volume out of them never moves: a plain or ⌘/⇧ drop copies, the Trash refuses them.
    @Test func searchResultsOnAReadOnlyVolumeAreCopiedNotMoved() async throws {
        let fixture = try await ModelFixture.make()
        let image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", kind: .diskImage, isReadOnly: true)
        let stick = FakeVolumeEvents.volume(name: "Stick", mountPoint: "/Volumes/Stick")
        try await fixture.setVolumes([image, stick])
        let drag = fixture.app.dragPasteboard
        let hits = [FileItem.file("/Volumes/Installer/Read Me.pdf"), FileItem.file("/Volumes/Stick/notes.txt")]
        let sources = drag.dropSources(for: hits)
        #expect(sources.map(\.isOnReadOnlyVolume) == [true, false])
        let target = drag.dropTarget(forFolder: URL(filePath: "/Volumes/Stick/Inbox", directoryHint: .isDirectory), isReadOnly: false, accessClass: .normal)
        for modifiers in [DropModifiers(), [.command], [.shift]] {
            #expect(DropPolicy.decide(sources: [sources[0]], target: target, modifiers: modifiers).operation == .copy, "\(modifiers)")
            #expect(DropPolicy.decide(sources: sources, target: target, modifiers: modifiers).operation == .copy, "a mixed drag copies")
        }
        #expect(DropPolicy.decide(sources: [sources[1]], target: target, modifiers: [.command]).operation == .move, "writable items still move")
        #expect(DropPolicy.decide(sources: [sources[0]], target: .trash, modifiers: []).isRefused)
        #expect(DropPolicy.decide(sources: sources, target: .trash, modifiers: [.option]).isRefused)
        #expect(DropPolicy.decide(sources: [sources[1]], target: .trash, modifiers: []).operation == .moveToTrash)
    }

    @Test func itemSourcesTreatPackagesAsFiles() async throws {
        let fixture = try await ModelFixture.make()
        let app = FileItem(url: URL(filePath: fixture.home + "/Tool.app", directoryHint: .isDirectory), kind: .package, typeDescription: "App")
        let folder = FileItem.folder(fixture.home + "/Stuff")
        let sources = fixture.app.dragPasteboard.dropSources(for: [app, folder])
        #expect(sources.map(\.isFolder) == [false, true])
    }

    @Test func locationTargetsFollowTheirProviders() async throws {
        let fixture = try await ModelFixture.make()
        let drag = fixture.app.dragPasteboard
        guard case .folder(let url, _, let readOnly, _) = drag.dropTarget(for: fixture.location("Documents")) else {
            Issue.record("a folder location transfers")
            return
        }
        #expect(url.modelPath == fixture.home + "/Documents" && !readOnly)
        #expect(drag.dropTarget(for: Location.trash) == .trash)
        let tag = TagRef(name: "Red", color: .red)
        #expect(drag.dropTarget(for: Location.tag(tag)) == .tag(tag))
        #expect(drag.dropTarget(for: Location.thisMac) == .refusing)
        #expect(DragPasteboard.fallbackDropBehavior(for: .special(.applications)) == .transfer)
        #expect(DragPasteboard.fallbackDropDestination(for: .special(.applications))?.modelPath == "/Applications")
        #expect(DragPasteboard.fallbackDropBehavior(for: .network) == .refuse)
        #expect(drag.dropTarget(for: NavigationDropDestination.trash) == .trash)
        #expect(drag.dropTarget(for: NavigationDropDestination.refuse) == .refusing)
    }

    @Test func secondaryButtonDragsAskEverywhere() async throws {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.txt"], in: "Documents")
        let drag = fixture.app.dragPasteboard
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects([fixture.url("Documents/a.txt") as NSURL])
        let target = drag.dropTarget(forFolder: fixture.url("Downloads"))
        drag.beginDrag(sequenceNumber: 7, isSecondaryButton: true)
        #expect(drag.isOwnDrag(7) && drag.isSecondaryButtonDrag(7))
        let right = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: 7, target: target, sourceMask: .every, modifierFlags: [])
        #expect(right.showsMenu, "a right-drag from the item list shows the drop menu over any target (OPS-025)")
        drag.beginDrag(sequenceNumber: 8, isSecondaryButton: false)
        let left = drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: 8, target: target, sourceMask: .every, modifierFlags: [])
        #expect(!left.showsMenu && left.operation == .move)
        drag.endDrag(sequenceNumber: 7)
        #expect(!drag.isOwnDrag(7) && !drag.isSecondaryButtonDrag(7))
        #expect(drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: .refusing, sourceMask: .every, modifierFlags: []).isRefused)
    }

    @Test func dragsWithoutFilesCopyIntoWritableFolders() async throws {
        let fixture = try await ModelFixture.make()
        let drag = fixture.app.dragPasteboard
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.setString("Some text", forType: .string)
        let folder = drag.dropTarget(forFolder: fixture.url("Downloads"))
        #expect(drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: folder, sourceMask: .every, modifierFlags: []).operation == .copy)
        let readOnly = drag.dropTarget(forFolder: fixture.url("Downloads"), isReadOnly: true)
        #expect(drag.decision(for: fixture.fakes.pasteboard, sequenceNumber: nil, target: readOnly, sourceMask: .every, modifierFlags: []).isRefused)
    }

    // MARK: OPS-032

    @Test func onlyZipArchivesAcceptDrops() {
        let zip = URL(filePath: "/data/Archive.zip")
        let file = DropSource(url: URL(filePath: "/data/a.txt"), isFolder: false, volumeID: "/")
        #expect(DropPolicy.acceptsDrops(onArchive: zip))
        #expect(!DropPolicy.acceptsDrops(onArchive: URL(filePath: "/data/Archive.7z")))
        #expect(DropPolicy.decideArchiveDrop(sources: [file], archive: zip).operation == .copy)
        #expect(DropPolicy.decideArchiveDrop(sources: [file], archive: zip, isReadOnly: true).isRefused)
        #expect(DropPolicy.decideArchiveDrop(sources: [file], archive: zip, sourceMask: .move).isRefused)
        #expect(DropPolicy.decideArchiveDrop(sources: [DropSource(url: zip, isFolder: false, volumeID: "/")], archive: zip).isRefused,
                "an archive is never dropped into itself")
        let parent = DropSource(url: URL(filePath: "/data"), isFolder: true, volumeID: "/")
        #expect(DropPolicy.decideArchiveDrop(sources: [parent], archive: zip).isRefused)
        #expect(DropPolicy.decideArchiveDrop(sources: [], archive: zip).isRefused)
    }

    @Test func droppingOntoAZipAddsTheFilesAsEntries() async throws {
        let fixture = try await ModelFixture.make()
        let items = fixture.files(["a.txt", "b.txt"], in: "Documents")
        let archive = fixture.url("Documents/Archive.zip")
        let id = await fixture.app.dragPasteboard.performArchiveDrop(.files(items.map(\.url)), onto: archive,
                                                                     origin: OperationOrigin(windowID: nil, tabID: nil))
        #expect(id != nil)
        let intent = try #require(fixture.fakes.jobs.intents.last)
        guard case .addToArchive(let target, let added, let inner) = intent else {
            Issue.record("expected an archive update, got \(intent)")
            return
        }
        #expect(target == archive && added == items.map(\.url) && inner.isEmpty)
        #expect(intent.kind == .addToArchive && intent.itemCount == 2)
        #expect(intent.destinationFolder?.modelPath == fixture.home + "/Documents")
        #expect(await fixture.app.dragPasteboard.performArchiveDrop(.files(items.map(\.url)), onto: fixture.url("Documents/A.rar"),
                                                                    origin: OperationOrigin(windowID: nil, tabID: nil)) == nil)
    }
}
