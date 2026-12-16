import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// NAV-011, TAB-082 and SEARCH-G009 in the item list: a folder reference dragged from the address
/// bar (the location icon or a breadcrumb segment) creates an alias, ⌥ a copy, and is never
/// moved; a dragged tab is refused; files dropped on a tag view's background are tagged and the
/// status bar says "Add Tag “Red”".
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct FolderReferenceDropTests {
    /// The copy-and-link mask of the address bar's folder-reference drags.
    private static let referenceMask: NSDragOperation = [.copy, .link]

    /// Documents with a folder "Invoices"; Downloads is the dragged folder (same volume).
    private func fixture() async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.folders(["Invoices"], in: "Documents")
        fixture.files(["notes.txt"], in: "Documents")
        fixture.files(["dragged.txt"], in: "Downloads")
        try await fixture.open("Documents")
        return fixture
    }

    private func downloads(_ fixture: BrowserFixture) -> URL {
        URL(filePath: fixture.home + "/Downloads", directoryHint: .isDirectory)
    }

    /// A drag that holds the address bar's pasteboard item for `folder` (a tab's proxy icon adds
    /// the tab's identity).
    private func referenceDrag(of folder: URL, tabID: UUID? = nil, in fixture: BrowserFixture) -> FakeDraggingInfo {
        let info = FakeDraggingInfo(urls: [], mask: Self.referenceMask, window: fixture.hostWindow)
        info.pasteboard.clearContents()
        info.pasteboard.writeObjects([DragPasteboard.folderReferenceItem(for: folder, tabID: tabID)])
        return info
    }

    private func item(_ fixture: BrowserFixture, _ name: String) throws -> FileItem {
        try #require(fixture.tab.contents.item(withID: fixture.rowID(name)))
    }

    @Test func aFolderReferenceOnAFolderItemCreatesAnAliasAndOptionCopiesIt() async throws {
        let fixture = try await fixture()
        let info = referenceDrag(of: downloads(fixture), in: fixture)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let invoices = try item(fixture, "Invoices")

        let plain = target.proposal(for: info, over: invoices, modifierFlags: [])
        #expect(plain.operation == .link)
        #expect(plain.description == DropDescription(operation: .createAlias, destinationName: "Invoices"))
        guard case .transfer(let decision, let destination, _) = plain.action else {
            Issue.record("no transfer: \(plain.action)")
            return
        }
        #expect(decision.operation == .alias)
        #expect(destination.browserPath == fixture.home + "/Documents/Invoices")

        let option = target.proposal(for: info, over: invoices, modifierFlags: .option)
        #expect(option.operation == .copy)
        #expect(option.description == DropDescription(operation: .copy, destinationName: "Invoices"))
        // ⌘ (move for files) and ⇧ never move the referenced folder.
        for flags: NSEvent.ModifierFlags in [.command, .shift, [.option, .command]] {
            let proposal = target.proposal(for: info, over: invoices, modifierFlags: flags)
            #expect(proposal.operation == .link, "\(flags)")
            #expect(proposal.description?.operation != .move)
        }

        // Performing the plain drop submits one alias job in Invoices; nothing is moved or copied.
        let before = fixture.fakes.jobs.intents.count
        #expect(target.perform(plain, info: info, at: .zero, in: try #require(fixture.controller).view))
        try await eventuallyOnMain("the alias job is submitted") { fixture.fakes.jobs.intents.count > before }
        let intents = Array(fixture.fakes.jobs.intents.dropFirst(before))
        guard case .createAliases(let targets, let folder, _)? = intents.first else {
            Issue.record("expected an alias job, got \(intents)")
            return
        }
        #expect(targets.map(\.browserPath) == [fixture.home + "/Downloads"])
        #expect(folder?.browserPath == fixture.home + "/Documents/Invoices")
        #expect(!intents.contains { intent in
            switch intent {
            case .move, .copy, .transfer: true
            default: false
            }
        })
    }

    @Test func aFolderReferenceOnTheBackgroundOfAFolderOnTheSameVolumeCreatesAnAlias() async throws {
        let fixture = try await fixture()
        let info = referenceDrag(of: downloads(fixture), in: fixture)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let background = target.proposal(for: info, over: nil, modifierFlags: [])
        #expect(background.highlight == .background)
        #expect(background.operation == .link, "a plain drop of a folder on the same volume would otherwise move it")
        guard case .transfer(let decision, let destination, _) = background.action else {
            Issue.record("no transfer: \(background.action)")
            return
        }
        #expect(decision.operation == .alias)
        #expect(destination.browserPath == fixture.home + "/Documents")
        #expect(target.proposal(for: info, over: nil, modifierFlags: .option).operation == .copy)
        #expect(target.proposal(for: info, over: nil, modifierFlags: .command).operation == .link)

        // The same folder dragged from the item list itself (no reference marker) still moves.
        let files = FakeDraggingInfo(urls: [downloads(fixture)], window: fixture.hostWindow)
        defer { files.release() }
        #expect(target.proposal(for: files, over: nil, modifierFlags: []).operation == .move)
    }

    @Test func aDraggedTabIsRefusedEverywhereInTheList() async throws {
        let fixture = try await fixture()
        let info = referenceDrag(of: downloads(fixture), tabID: UUID(), in: fixture)
        defer { info.release() }
        let target = fixture.context.dropTarget
        #expect(DragPasteboard.isTabDrag(SystemPasteboard(info.draggingPasteboard)))
        let candidates: [FileItem?] = [try item(fixture, "Invoices"), try item(fixture, "notes.txt"), nil]
        for item in candidates {
            for flags: NSEvent.ModifierFlags in [[], .option, .command] {
                let proposal = target.proposal(for: info, over: item, modifierFlags: flags)
                #expect(proposal.operation.isEmpty, "\(item?.name ?? "background") \(flags)")
                #expect(proposal.description == nil)
            }
        }
        // A drop that slips through anyway performs nothing.
        let before = fixture.fakes.jobs.intents.count
        #expect(!target.perform(.refused, info: info, at: .zero, in: try #require(fixture.controller).view))
        await fixture.settle()
        #expect(fixture.fakes.jobs.intents.count == before)
    }

    // MARK: SEARCH-G009

    @Test func filesDroppedOnATagViewAreTaggedAndTheStatusBarSaysAddTag() async throws {
        let fixture = try await BrowserFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        let file = fixture.files(["plan.pdf"], in: "Downloads")[0]
        try await fixture.open("Documents")
        let tab = fixture.tab
        let red = TagRef(name: "Red", color: .red)
        Task { await tab.navigate(to: .tag(red)) }
        try await eventuallyOnMain { fixture.fakes.search.openStreamCount > 0 }
        fixture.fakes.search.send(.finished(.init(hitCount: 0)))
        try await eventuallyOnMain("the tag view takes drops") {
            if case .addTag(let tag) = tab.capabilities.dropBehavior { return tag.name == "Red" }
            return false
        }
        let recorder = DropStatusRecorder()
        recorder.install(in: fixture.environment)
        let info = FakeDraggingInfo(urls: [file.url], window: fixture.hostWindow)
        defer { info.release() }
        let target = fixture.context.dropTarget

        for flags: NSEvent.ModifierFlags in [[], .option, .command, .shift] {
            let proposal = target.proposal(for: info, over: nil, modifierFlags: flags)
            #expect(proposal.highlight == .background)
            // The generic badge without "+": the files stay where they are.
            #expect(proposal.operation == .generic, "\(flags)")
            guard case .tag(let decision) = proposal.action, case .addTag(let tag) = decision.operation else {
                Issue.record("no tag drop: \(proposal.action)")
                return
            }
            #expect(tag.name == "Red")
        }

        // While hovering, the status bar shows the hint in the UI language.
        let proposal = target.proposal(for: info, over: nil, modifierFlags: [])
        LocalizationOverride.$language.withValue("en") { target.update(proposal) }
        #expect(recorder.last?.text == "Add Tag “Red”")
        #expect(recorder.last?.windowID == fixture.window?.id)
        target.dragExited()
        #expect(recorder.last?.text == nil)
        LocalizationOverride.$language.withValue("de") { target.update(proposal) }
        #expect(recorder.last?.text == "Tag „Red“ hinzufügen")
        // The hint does not depend on the drop-description HUD setting.
        try await fixture.set(false, for: AppSettings.Keys.filesDragShowDropDescription)
        target.dragExited()
        LocalizationOverride.$language.withValue("en") { target.update(proposal) }
        #expect(recorder.last?.text == "Add Tag “Red”")
        #expect(proposal.description == nil, "the HUD has no caption for tag drops")

        // Dropping tags the file; nothing is moved or copied.
        let before = fixture.fakes.jobs.intents.count
        #expect(target.perform(proposal, info: info, at: .zero, in: try #require(fixture.controller).view))
        try await eventuallyOnMain("the tag is written") { fixture.fakes.jobs.intents.count > before }
        let intents = Array(fixture.fakes.jobs.intents.dropFirst(before))
        guard case .writeProperties(let targets, let changes)? = intents.first else {
            Issue.record("expected a tag write, got \(intents)")
            return
        }
        #expect(targets == [file.url])
        #expect(changes == [.addTags([FinderTag(name: "Red", color: .red)])])
        #expect(intents.count == 1)
        #expect(recorder.last?.text == nil, "the drop clears the status bar")
    }
}
