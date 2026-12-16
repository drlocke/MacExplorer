import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Acceptance criteria of file operations (CHECK §4) and their announcements (A11Y-G021,
/// A11Y-G022) that the model owns.
@MainActor
@Suite("Operations acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct OperationsAcceptanceTests {
    /// Opens a key window at a folder and waits until its folder watch runs.
    private func openKeyWindow(_ fixture: ModelFixture, at folder: String) async throws -> (WindowModel, TabModel) {
        let window = try await fixture.openWindow(at: folder)
        fixture.app.keyWindowID = window.id
        let path = fixture.home + "/" + folder
        try await eventuallyOnMain("watch of \(folder)") { fixture.fakes.watcher.contentSubscriptionCount(for: path) >= 1 }
        await fixture.settle()
        fixture.scheduler.advance(by: 1)
        return (window, try #require(window.activeTab))
    }

    /// The created items appear in the folder (the watcher reports them).
    private func appear(_ fixture: ModelFixture, _ names: [String], in folder: String) -> [FileItem] {
        let items = names.map { fixture.fileSystem.addFile(fixture.home + "/" + folder + "/" + $0) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: items.map(\.url)), in: fixture.home + "/" + folder)
        return items
    }

    // MARK: OPS-011

    @Test func pastedItemsAreSelectedAndRevealedOnlyInTheOriginatingTab() async throws {
        let fixture = try await ModelFixture.make()
        let other = fixture.files(["keep.txt"], in: "Downloads")[0]
        let (window, tab) = try await openKeyWindow(fixture, at: "Downloads")
        let browser = RecordingBrowserViewController()
        tab.browserView = browser
        let second = window.openTab(at: fixture.location("Downloads"))
        try await fixture.waitUntilLoaded(second)
        second.selection.select(other.id)
        window.select(tab)

        let sources = ["a.txt", "b.txt", "c.txt"].map { fixture.url("Documents/" + $0) }
        let id = try #require(await fixture.app.operations.submit(.copy(sources: sources, destination: fixture.url("Downloads")),
                                                                  origin: OperationOrigin(windowID: window.id, tabID: tab.id, selectsResults: true)))
        let created = ["a.txt", "b.txt", "c.txt"].map { fixture.url("Downloads/" + $0) }
        fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: created))
        _ = await fixture.app.operations.completion(of: id)
        let items = appear(fixture, ["a.txt", "b.txt", "c.txt"], in: "Downloads")
        try await eventuallyOnMain("the pasted items are selected") { tab.selection.selectedIDs == Set(items.map(\.id)) }
        #expect(browser.revealed.last?.items.first == items[0].id, "the first is scrolled into view")
        #expect(browser.revealed.last?.selects == true)
        #expect(second.selection.selectedIDs == [other.id], "the other tab keeps its own selection")
    }

    @Test func undoingMoveToTrashSelectsTheRestoredItemsInTheTabThatUndid() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fakes.runner.setAutoOutcome { _ in nil }
        let (window, first) = try await openKeyWindow(fixture, at: "Documents")
        let second = window.openTab(at: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(second)
        let trashed = fixture.home + "/Documents/memo.txt"
        fixture.app.undo.register(undoRecord(.moveToTrash, from: trashed, to: fixture.home + "/.Trash/memo.txt"),
                                  origin: OperationOrigin(windowID: window.id, tabID: first.id, selectsResults: true))
        let undo = Task { await fixture.app.undo.undo(anchor: .window(window.id), invokingTabID: second.id) }
        try await eventuallyOnMain("the undo job runs") { fixture.fakes.runner.submittedJobs.count == 1 }
        let job = try #require(fixture.fakes.runner.submittedJobs.last)
        fixture.fakes.runner.finish(job.id, outcome: OperationOutcome(affectedItems: [URL(filePath: trashed)]))
        _ = await undo.value
        let restored = appear(fixture, ["memo.txt"], in: "Documents")
        try await eventuallyOnMain("the restored item is selected in the undoing tab") { second.selection.selectedIDs == [restored[0].id] }
        #expect(first.selection.isEmpty)
    }

    // MARK: OPS-022, OPS-039

    @Test func firmlinkedPathsOfTheStartupDiskAreOneVolume() async throws {
        let fixture = try await ModelFixture.make()
        let drag = fixture.app.dragPasteboard
        let users = URL(filePath: "/Users/alex/Documents/report.txt")
        let data = URL(filePath: "/System/Volumes/Data/Users/alex/Desktop", directoryHint: .isDirectory)
        #expect(drag.volumeKey(for: users) == drag.volumeKey(for: data))
        #expect(drag.volumeKey(for: URL(filePath: "/private/tmp/x")) == "/")
        let decision = DropPolicy.decide(sources: drag.dropSources(for: [users], target: drag.dropTarget(forFolder: data)),
                                         target: drag.dropTarget(forFolder: data), modifiers: [])
        #expect(decision.operation == .move, "same volume: move")
        let stick = drag.dropTarget(forFolder: URL(filePath: "/Volumes/Stick/Inbox", directoryHint: .isDirectory))
        #expect(DropPolicy.decide(sources: drag.dropSources(for: [users], target: stick), target: stick, modifiers: []).operation == .copy)
        // The firmlinked form of the same folder is the same folder: no drop into itself.
        let folder = URL(filePath: "/Users/alex/Projects", directoryHint: .isDirectory)
        let inside = drag.dropTarget(forFolder: URL(filePath: "/System/Volumes/Data/Users/alex/Projects/Sub", directoryHint: .isDirectory))
        #expect(DropPolicy.decide(sources: [DropSource(url: folder, isFolder: true, volumeID: "/")], target: inside, modifiers: []).isRefused)
    }

    @Test func aFolderCannotBeDroppedIntoItselfThroughASymbolicLink() async throws {
        let fixture = try await ModelFixture.make()
        let drag = fixture.app.dragPasteboard
        let folder = fixture.url("Documents/A")
        var link = FileItem.file(fixture.home + "/Desktop/B link", kind: .symlink, flags: .linkTargetIsDirectory)
        link.linkTarget = URL(filePath: fixture.home + "/Documents/A/B", directoryHint: .isDirectory)
        let target = try #require(drag.dropTarget(forItem: link))
        guard case .folder(let resolved, _, _, _) = target else {
            Issue.record("expected a folder target")
            return
        }
        #expect(resolved.modelPath == fixture.home + "/Documents/A/B", "the link drops into its target")
        let decision = DropPolicy.decide(sources: [DropSource(url: folder, isFolder: true, volumeID: "/")], target: target, modifiers: [])
        #expect(decision.isRefused)
        #expect(decision.cursorOperation.isEmpty, "no badge")
        // A file link or a broken link is no drop target.
        #expect(drag.dropTarget(forItem: FileItem.file(fixture.home + "/Desktop/file link", kind: .symlink)) == nil)
        let other = try #require(drag.dropTarget(forItem: FileItem.folder(fixture.home + "/Music")))
        #expect(!DropPolicy.decide(sources: [DropSource(url: folder, isFolder: true, volumeID: "/")], target: other, modifiers: []).isRefused)
    }

    // MARK: OPS-075, VIEW-193

    @Test func trashingTheSelectionSelectsTheNextItemWhereverTheFocusWas() async throws {
        let fixture = try await ModelFixture.make()
        let items = fixture.files((1...6).map { "item\($0).txt" }, in: "Documents")
        let (_, tab) = try await openKeyWindow(fixture, at: "Documents")
        // Items 3 and 4 selected, the focus on item 1 (⌘-click selection) …
        tab.selection.setSelection([items[2].id, items[3].id], focus: items[0].id)
        for item in [items[2], items[3]] { fixture.fileSystem.remove(item.url.path) }
        // … removed in two folder events, as FSEvents may deliver them.
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[2].url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { !tab.contents.snapshot.contains(items[2].id) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[3].url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { !tab.contents.snapshot.contains(items[3].id) }
        #expect(tab.selection.selectedIDs == [items[4].id], "item 5 is selected")
        #expect(tab.selection.focusedID == items[4].id)

        // Without any focus, and for the last item, the previous one is selected.
        tab.selection.setSelection([items[5].id], focus: nil)
        fixture.fileSystem.remove(items[5].url.path)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[5].url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { tab.selection.selectedIDs == [items[4].id] }
    }

    @Test func trashingTheSelectionInDetailsWithInlineRowsSelectsTheNextItem() async throws {
        let fixture = try await ModelFixture.make()
        let items = fixture.files((1...6).map { "item\($0).txt" }, in: "Documents")
        let (_, tab) = try await openKeyWindow(fixture, at: "Documents")
        // Details shows the inline expansion: the selection's row source is the expansion, whose
        // rows refresh in their own contents observer (the real window's order, OPS-075).
        let expansion = tab.inlineExpansion
        #expect(expansion.isSelectable(items[2].id))
        // Items 3 and 4 selected, the focus on item 3 (⇧-click selection) …
        tab.selection.setSelection([items[2].id, items[3].id], focus: items[2].id)
        #expect(tab.selection.focusedItem?.name == "item3.txt")
        for item in [items[2], items[3]] { fixture.fileSystem.remove(item.url.path) }
        // … removed in one folder event.
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[2].url, items[3].url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain("the trashed items leave the list") { tab.contents.snapshot.count == 4 }
        #expect(tab.selection.selectedIDs == [items[4].id], "item 5 is selected")
        #expect(tab.selection.focusedID == items[4].id)
        #expect(!expansion.isSelectable(items[2].id))
        #expect(expansion.isSelectable(items[4].id))

        // The last item goes: the previous one takes selection and focus.
        tab.selection.select(items[5].id)
        fixture.fileSystem.remove(items[5].url.path)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[5].url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { tab.selection.selectedIDs == [items[4].id] }
        #expect(tab.selection.focusedID == items[4].id)
    }

    @Test func trashingChildRowsOfAnExpandedFolderSelectsTheNextChild() async throws {
        let fixture = try await ModelFixture.make()
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Alpha")
        let children = fixture.files(["a.txt", "b.txt", "c.txt", "d.txt"], in: "Documents/Alpha")
        fixture.files(["z.txt"], in: "Documents")
        let (_, tab) = try await openKeyWindow(fixture, at: "Documents")
        let expansion = tab.inlineExpansion
        let alpha = fixture.id("Documents/Alpha")
        expansion.expand([alpha])
        try await eventuallyOnMain("the children load") { expansion.children(of: alpha).count == 4 }
        let alphaPath = fixture.home + "/Documents/Alpha"
        try await eventuallyOnMain("the expanded folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: alphaPath) >= 1 }
        // b.txt and c.txt selected, the focus on b.txt; both go to the Trash.
        tab.selection.setSelection([children[1].id, children[2].id], focus: children[1].id)
        #expect(tab.selection.count == 2)
        for item in [children[1], children[2]] { fixture.fileSystem.remove(item.url.path) }
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [children[1].url, children[2].url]), in: alphaPath)
        try await eventuallyOnMain("the folder is listed again") {
            fixture.scheduler.advance(by: 0.2)
            return expansion.children(of: alpha).count == 2
        }
        #expect(tab.selection.selectedIDs == [children[3].id], "d.txt, the next child, is selected")
        #expect(tab.selection.focusedID == children[3].id)

        // The last child goes: the previous child is selected.
        fixture.fileSystem.remove(children[3].url.path)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [children[3].url]), in: alphaPath)
        try await eventuallyOnMain("the folder is listed again") {
            fixture.scheduler.advance(by: 0.2)
            return expansion.children(of: alpha).count == 1
        }
        #expect(tab.selection.selectedIDs == [children[0].id])
        #expect(tab.selection.focusedID == children[0].id)

        // Collapsing still only prunes: nothing else is selected.
        expansion.collapse([alpha])
        #expect(tab.selection.selectedIDs.isEmpty)
    }

    // MARK: A11Y-G021

    @Test func undoAndRedoAnnounceTheirMenuTitles() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            fixture.fakes.runner.setAutoOutcome { job in OperationOutcome(undo: undoRecord(job.kind, from: "/inverse/b", to: "/inverse/a")) }
            let undo = fixture.app.undo
            undo.register(undoRecord(.rename, from: "/x/a.txt", to: "/x/b.txt"), origin: .none)
            _ = await undo.undo()
            try await eventuallyOnMain("Undo is announced") {
                fixture.scheduler.advance(by: 0.6)
                return fixture.fakes.announcements.texts.contains("Undo Rename “b.txt”")
            }
            _ = await undo.redo()
            try await eventuallyOnMain("Redo is announced") {
                fixture.scheduler.advance(by: 0.6)
                return fixture.fakes.announcements.texts.contains("Redo Rename “a”")
            }
        }
    }

    @Test func operationAnnouncementsNameDestinationsByTheirDisplayName() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            var details = ItemDetails()
            details.localizedDisplayName = "Schreibtisch"
            fixture.fileSystem.setDetails(details, for: fixture.home + "/Desktop")
            _ = try await fixture.openWindow(at: "Desktop")
            try await eventuallyOnMain("the localized name is known") { fixture.app.displayName(ofFolder: fixture.url("Desktop")) == "Schreibtisch" }
            fixture.scheduler.advance(by: 1)
            let sources = [fixture.url("Documents/a.txt"), fixture.url("Documents/b.txt")]
            let id = try #require(await fixture.app.operations.submit(.copy(sources: sources, destination: fixture.url("Desktop"))))
            try await eventuallyOnMain { fixture.app.operations.job(id) != nil }
            fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [fixture.url("Desktop/a.txt"), fixture.url("Desktop/b.txt")]))
            _ = await fixture.app.operations.completion(of: id)
            try await eventuallyOnMain("the finish is announced") {
                fixture.scheduler.advance(by: 0.6)
                return fixture.fakes.announcements.texts.contains("Copied 2 items to Schreibtisch")
            }
            #expect(!fixture.fakes.announcements.texts.contains { $0.contains(fixture.home) }, "never a path")
        }
    }

    // MARK: A11Y-G022

    @Test func threeCreationsAndOneDeletionAreOneAnnouncement() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let old = fixture.files(["old.txt"], in: "Downloads")[0]
            _ = try await openKeyWindow(fixture, at: "Downloads")
            let folder = fixture.home + "/Downloads"
            let added = (1...3).map { fixture.fileSystem.addFile(folder + "/new\($0).txt") }
            fixture.fileSystem.remove(old.url.path)
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added[0].url]), in: folder)
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added[1].url, added[2].url], removed: [old.url]), in: folder)
            let tab = try #require(fixture.app.keyWindow?.activeTab)
            try await eventuallyOnMain { added.allSatisfy { tab.contents.snapshot.contains($0.id) } && !tab.contents.snapshot.contains(old.id) }
            fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.2)
            try await eventuallyOnMain("one announcement") {
                fixture.scheduler.advance(by: 0.1)
                return fixture.fakes.announcements.texts.contains("3 items added, 1 removed")
            }
            #expect(fixture.fakes.announcements.texts.filter { $0.contains("added") }.count == 1)
        }
    }

    @Test func theAppsOwnJobInTheTabIsNotAnnounced() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let (window, tab) = try await openKeyWindow(fixture, at: "Downloads")
            let posted = fixture.fakes.announcements.texts.count
            let id = try #require(await fixture.app.operations.submit(.copy(sources: [fixture.url("Documents/a.txt")], destination: fixture.url("Downloads")),
                                                                      origin: OperationOrigin(windowID: window.id, tabID: tab.id, selectsResults: true)))
            // The engine's writes reach the folder watch before the job reports its end.
            let copied = appear(fixture, ["a.txt"], in: "Downloads")
            try await eventuallyOnMain { tab.contents.snapshot.contains(copied[0].id) }
            fixture.fakes.runner.finish(id, outcome: OperationOutcome(createdItems: [copied[0].url]))
            _ = await fixture.app.operations.completion(of: id)
            fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.5)
            await fixture.settle()
            let texts = fixture.fakes.announcements.texts.dropFirst(posted)
            #expect(!texts.contains { $0.hasSuffix("added") }, "\(Array(texts))")
        }
    }

    @Test func removingTheFocusedItemMovesTheFocusAndSaysSo() async throws {
        try await LocalizationOverride.$language.withValue("en") {
            let fixture = try await ModelFixture.make()
            let items = fixture.files(["a.txt", "b.txt", "c.txt"], in: "Downloads")
            let (_, tab) = try await openKeyWindow(fixture, at: "Downloads")
            tab.selection.select(items[1].id)
            fixture.fileSystem.remove(items[1].url.path)
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[1].url]), in: fixture.home + "/Downloads")
            try await eventuallyOnMain { tab.selection.focusedID == items[2].id }
            fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.2)
            try await eventuallyOnMain("focus moved") {
                fixture.scheduler.advance(by: 0.1)
                return fixture.fakes.announcements.texts.contains("b.txt removed. Focus moved to c.txt")
            }
            // The last item: the focus moves to the previous one.
            fixture.scheduler.advance(by: 1)
            fixture.fileSystem.remove(items[2].url.path)
            fixture.fakes.watcher.sendChanges(DirectoryChangeSet(removed: [items[2].url]), in: fixture.home + "/Downloads")
            try await eventuallyOnMain { tab.selection.focusedID == items[0].id }
            fixture.scheduler.advance(by: FolderChangeAnnouncer.window + 0.2)
            try await eventuallyOnMain("focus moved back") {
                fixture.scheduler.advance(by: 0.1)
                return fixture.fakes.announcements.texts.contains { $0.hasSuffix("Focus moved to a.txt") }
            }
        }
    }
}
