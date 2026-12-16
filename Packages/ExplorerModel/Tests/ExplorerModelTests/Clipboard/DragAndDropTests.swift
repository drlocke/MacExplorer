import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite struct DropPolicyTests {
    private let folder = URL(filePath: "/Volumes/A/Target", directoryHint: .isDirectory)

    private func source(_ path: String, volume: String? = "A", folder: Bool = false, readOnly: Bool = false) -> DropSource {
        DropSource(url: URL(filePath: path, directoryHint: folder ? .isDirectory : .notDirectory), isFolder: folder, volumeID: volume,
                   isOnReadOnlyVolume: readOnly)
    }

    private func target(volume: String? = "A", readOnly: Bool = false, access: FolderAccessClass? = .normal) -> DropTarget {
        .folder(folder, volumeID: volume, isReadOnly: readOnly, accessClass: access)
    }

    // MARK: OPS-022

    @Test func sameVolumeMovesAndCrossVolumeCopies() {
        #expect(DropPolicy.decide(sources: [source("/Volumes/A/x.txt")], target: target(), modifiers: []).operation == .move)
        #expect(DropPolicy.decide(sources: [source("/Volumes/B/x.txt", volume: "B")], target: target(), modifiers: []).operation == .copy)
        #expect(DropPolicy.decide(sources: [source("/Volumes/A/x.txt", readOnly: true)], target: target(), modifiers: []).operation == .copy)
        #expect(DropPolicy.decide(sources: [source("/Volumes/A/App.app", folder: false)], target: target(), modifiers: []).operation == .move)
        #expect(DropPolicy.decide(sources: [source("/Volumes/A/x.txt")], target: .trash, modifiers: []).operation == .moveToTrash)
        #expect(DropPolicy.decide(sources: [source("/Volumes/A/x.txt")], target: .trash, modifiers: [.option]).operation == .deletePermanently)
    }

    @Test func copyOnlySourcesCopyEvenOnTheSameVolume() {
        let decision = DropPolicy.decide(sources: [source("/Volumes/A/x.txt")], target: target(), modifiers: [], sourceMask: .copy)
        #expect(decision.operation == .copy)
    }

    // MARK: OPS-023

    @Test func modifiersDecide() {
        let cross = [source("/Volumes/B/x.txt", volume: "B")]
        let same = [source("/Volumes/A/x.txt")]
        #expect(DropPolicy.decide(sources: same, target: target(), modifiers: [.option]).operation == .copy)
        #expect(DropPolicy.decide(sources: cross, target: target(), modifiers: [.command]).operation == .move)
        #expect(DropPolicy.decide(sources: cross, target: target(), modifiers: [.shift]).operation == .move)
        #expect(DropPolicy.decide(sources: cross, target: target(), modifiers: [.option, .command]).operation == .alias)
    }

    // MARK: OPS-038

    @Test func dragsWithinTheSameFolder() {
        let inPlace = [source("/Volumes/A/Target/x.txt")]
        #expect(DropPolicy.decide(sources: inPlace, target: target(), modifiers: []).isRefused)
        #expect(DropPolicy.decide(sources: inPlace, target: target(), modifiers: [.option]).operation == .copy)
        #expect(DropPolicy.decide(sources: inPlace, target: target(), modifiers: [.option, .command]).operation == .alias)
        #expect(DropPolicy.decide(sources: inPlace, target: target(), modifiers: [.command]).isRefused)
    }

    // MARK: OPS-039

    @Test func invalidTargetsAreRefused() {
        let folderSource = source("/Volumes/A/Target", folder: true)
        #expect(DropPolicy.decide(sources: [folderSource], target: target(), modifiers: []).isRefused)
        let parent = source("/Volumes/A", folder: true)
        #expect(DropPolicy.decide(sources: [parent], target: target(), modifiers: []).isRefused)
        #expect(DropPolicy.decide(sources: [source("/Volumes/B/x", volume: "B")], target: target(readOnly: true), modifiers: []).isRefused)
        #expect(DropPolicy.decide(sources: [source("/Volumes/B/x", volume: "B")], target: .refusing, modifiers: []).isRefused)
        let writeOnly = DropPolicy.decide(sources: [source("/Volumes/B/x", volume: "B")], target: target(access: .writeOnly), modifiers: [])
        #expect(writeOnly.operation == .copy)
        #expect(writeOnly.needsDropBoxWarning)
        #expect(!DropPolicy.decide(sources: [source("/Volumes/B/x", volume: "B")], target: target(access: .writeOnly), modifiers: [],
                                   warnsBeforeDropBox: false).needsDropBoxWarning)
    }

    @Test func tagViewsAddTags() {
        let tag = TagRef(name: "Red", color: .red)
        #expect(DropPolicy.decide(sources: [source("/Volumes/A/x.txt")], target: .tag(tag), modifiers: []).operation == .addTag(tag))
    }

    @Test func theDropMenuDecidesWhenAsked() {
        // The menu itself (Copy Here, Move Here, Create Alias Here, Cancel; OPS-025) is
        // ExplorerDesign's DropMenu; the policy only says whether it decides.
        let decision = DropPolicy.decide(sources: [source("/Volumes/A/x.zip")], target: target(), modifiers: [], alwaysAsks: true)
        #expect(decision.showsMenu)
        #expect(!decision.isRefused && decision.cursorOperation != [])
    }

    @Test func hoverHintsCoverOnlyTheDropsWithoutADesignCaption() {
        LocalizationOverride.withLanguage("en") {
            #expect(DropOperation.addTag(TagRef(name: "Red", color: .red)).hoverHint == "Add Tag “Red”")
            #expect(DropOperation.deletePermanently.hoverHint == "Delete Permanently")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DropOperation.addTag(TagRef(name: "Rot", color: .red)).hoverHint == "Tag „Rot“ hinzufügen")
            #expect(DropOperation.deletePermanently.hoverHint == "Endgültig löschen")
        }
        // Moves, copies, aliases and Move to Trash are described by ExplorerDesign's
        // DropDescription (OPS-024, D-74).
        for operation in [DropOperation.none, .move, .copy, .alias, .moveToTrash] {
            #expect(operation.hoverHint == nil, "\(operation)")
        }
        #expect(DropOperation.alias.dragOperation == .link)
        #expect(DropOperation.copy.dragOperation == .copy)
    }
}

@MainActor
@Suite struct DropOperationResolverTests {
    @Test func theCaptionEqualsThePerformedOperationForEveryModifierCombination() {
        let combinations: [NSEvent.ModifierFlags] = [[], .option, .command, .shift, [.option, .command], [.option, .shift]]
        let sources = [
            [DropSource(url: URL(filePath: "/Volumes/A/x.txt"), isFolder: false, volumeID: "A")],
            [DropSource(url: URL(filePath: "/Volumes/B/x.txt"), isFolder: false, volumeID: "B")],
        ]
        let target = DropTarget.folder(URL(filePath: "/Volumes/A/T", directoryHint: .isDirectory), volumeID: "A", isReadOnly: false, accessClass: .normal)
        for flags in combinations {
            for sourceList in sources {
                let updated = DropOperationResolver.decide(sources: sourceList, target: target, sourceMask: .every, modifierFlags: flags,
                                                           isSecondaryButton: false, settings: AppSettings())
                let performed = DropOperationResolver.decide(sources: sourceList, target: target, sourceMask: .every, modifierFlags: flags,
                                                             isSecondaryButton: false, settings: AppSettings())
                #expect(updated == performed)
                #expect([DropOperation.move, .copy, .alias].contains(updated.operation), "a drop into a folder always moves, copies or aliases")
            }
        }
    }

    @Test func narrowedMasksWithoutFlagsStillDecide() {
        #expect(DropOperationResolver.modifiers(sourceMask: .copy, modifierFlags: []) == [.option])
        #expect(DropOperationResolver.modifiers(sourceMask: .link, modifierFlags: []) == [.option, .command])
        #expect(DropOperationResolver.modifiers(sourceMask: .every, modifierFlags: [.shift]) == [.shift])
    }

    @Test func alwaysAskShowsTheMenu() {
        var settings = AppSettings()
        settings[AppSettings.Keys.keyboardAlwaysAskOnDrop] = true
        let decision = DropOperationResolver.decide(
            sources: [DropSource(url: URL(filePath: "/Volumes/B/x"), isFolder: false, volumeID: "B")],
            target: .folder(URL(filePath: "/Volumes/A/T"), volumeID: "A", isReadOnly: false, accessClass: .normal),
            sourceMask: .every, modifierFlags: [], isSecondaryButton: false, settings: settings
        )
        #expect(decision.showsMenu)
    }
}

/// A staging fake: "receives" promises by handing out receptions the test completes.
final class FakePromiseStaging: FilePromiseStaging {
    var failure: ExplorerError?
    private(set) var receptions: [FilePromiseReception] = []
    private(set) var removed: [URL] = []
    /// The destinations ``begin(_:destination:)`` was given, in call order.
    private(set) var destinations: [URL?] = []
    let stagingFolder = URL(filePath: "/Staging", directoryHint: .isDirectory)

    func begin(_ receivers: [NSFilePromiseReceiver], destination: URL?) throws(ExplorerError) -> FilePromiseReception {
        destinations.append(destination)
        if let failure { throw failure }
        let reception = FilePromiseReception(staging: stagingFolder)
        receptions.append(reception)
        return reception
    }

    func removeStaging(_ folder: URL) async {
        removed.append(folder)
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct DragPasteboardTests {
    @Test func dropContentsAreClassifiedInPreferenceOrder() async throws {
        let fixture = try await ModelFixture.make()
        let pasteboard = fixture.testPasteboard.pasteboard
        let spy = fixture.fakes.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(filePath: "/tmp/x") as NSURL])
        guard case .files(let urls) = fixture.app.dragPasteboard.content(of: spy) else {
            Issue.record("expected files")
            return
        }
        #expect(urls.count == 1)
        pasteboard.clearContents()
        pasteboard.writeObjects([URL(string: "https://example.com/page")! as NSURL])
        pasteboard.setString("Example", forType: NSPasteboard.PasteboardType("public.url-name"))
        guard case .webURL(let url, let title) = fixture.app.dragPasteboard.content(of: spy) else {
            Issue.record("expected a web URL")
            return
        }
        #expect(url.host() == "example.com")
        #expect(title == "Example")
        pasteboard.clearContents()
        pasteboard.setString("Some text", forType: .string)
        guard case .text("Some text") = fixture.app.dragPasteboard.content(of: spy) else {
            Issue.record("expected text")
            return
        }
        #expect(fixture.app.dragPasteboard.hasDroppableContent(spy))
    }

    @Test func droppedTextAndURLsCreateFiles() async throws {
        let fixture = try await ModelFixture.make()
        let folder = fixture.url("Documents")
        _ = await fixture.app.dragPasteboard.perform(.text("Hello"), operation: .copy, into: folder, origin: .none)
        guard case .newDocument(_, let name, _, .pasteAsNewFile)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a text document")
            return
        }
        #expect(name.hasSuffix(".txt"))
        _ = await fixture.app.dragPasteboard.perform(.webURL(URL(string: "https://example.com")!, title: "Example"), operation: .copy, into: folder,
                                                     origin: .none)
        guard case .createInternetShortcut(_, "Example", _)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected an internet shortcut")
            return
        }
    }

    @Test func droppedFilesFollowTheOperation() async throws {
        let fixture = try await ModelFixture.make()
        let folder = fixture.url("Documents")
        let files = [URL(filePath: fixture.home + "/Downloads/a.txt")]
        _ = await fixture.app.dragPasteboard.perform(.files(files), operation: .move, into: folder, origin: .none)
        guard case .move? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a move")
            return
        }
        _ = await fixture.app.dragPasteboard.perform(.files(files), operation: .alias, into: folder, origin: .none)
        guard case .createAliases(_, _, .createAlias)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected aliases")
            return
        }
        let inPlace = [URL(filePath: fixture.home + "/Documents/a.txt")]
        _ = await fixture.app.dragPasteboard.perform(.files(inPlace), operation: .copy, into: folder, origin: .none)
        guard case .duplicate? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a duplicate")
            return
        }
        #expect(fixture.app.stores.tags.entry(named: "Red")?.lastUsed == nil)
        _ = await fixture.app.dragPasteboard.perform(.files(files), operation: .addTag(TagRef(name: "Red", color: .red)), into: folder, origin: .none)
        guard case .writeProperties(_, let changes)? = fixture.fakes.jobs.intents.last else {
            Issue.record("expected a tag write")
            return
        }
        #expect(!changes.isEmpty)
        // MAC-G021: a tag applied by a drop becomes a recent tag.
        #expect(fixture.app.stores.tags.entry(named: "Red")?.lastUsed != nil)
    }

    // OPS-007: see FilePromiseTests.
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct DestinationPreflightTests {
    @Test func dropBoxesAskOncePerOperation() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        let files = (0..<5).map { URL(filePath: fixture.home + "/Documents/\($0).txt") }
        fixture.dialogs.dropBoxConfirmed = false
        #expect(await fixture.app.operations.submit(.copy(sources: files, destination: fixture.url("Inbox"))) == nil)
        #expect(fixture.dialogs.callNames == ["confirmDropBox"])
        guard case .confirmDropBox(let request) = fixture.dialogs.calls[0] else { return }
        LocalizationOverride.withLanguage("en") {
            #expect(DestinationPreflight.message(folderName: "Inbox") == "You can put items into “Inbox”, but you won’t be able to see them. Do you want to continue?")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DestinationPreflight.message(folderName: "Inbox") == "Du kannst Objekte in „Inbox“ ablegen, aber du wirst sie nicht sehen können. Möchtest du fortfahren?")
        }
        #expect(request.itemCount == 5)
        #expect(fixture.fakes.jobs.intents.isEmpty)
        fixture.dialogs.dropBoxConfirmed = true
        #expect(await fixture.app.operations.submit(.copy(sources: files, destination: fixture.url("Inbox"))) != nil)
    }

    @Test func noWarningWhenOffOrForNormalFolders() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.filesWarnBeforeDropBox.name: .bool(false)])
        fixture.fileSystem.addFolder(fixture.home + "/Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        #expect(await fixture.app.destinationPreflight.confirm(destination: fixture.url("Inbox"), itemCount: 1, windowID: nil))
        #expect(await fixture.app.destinationPreflight.confirm(destination: fixture.url("Documents"), itemCount: 1, windowID: nil))
        #expect(fixture.dialogs.calls.isEmpty)
    }
}
