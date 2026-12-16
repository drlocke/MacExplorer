import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// OPS-083, OPS-084, OPS-085, A11Y-G026: the inline rename editor.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct InlineRenameControllerTests {
    private func fixture(_ names: [String] = ["Report.final.docx", "b.txt", "c.txt"]) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make()
        fixture.files(names, in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        return fixture
    }

    private func field(_ fixture: BrowserFixture) throws -> FileNameTextField {
        try #require(fixture.context.rename.field)
    }

    @Test func renameShowsTheEditorInTheNameCellWithTheStemSelected() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("Report.final.docx")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let field = try field(fixture)
        let cell = try #require(field.superview as? NameCellView)
        #expect(cell.item?.id == id)
        #expect(cell.nameLabel.isHidden)
        let editor = try #require(field.currentEditor())
        #expect(editor.string == "Report.final.docx")
        #expect(editor.selectedRange == NSRange(location: 0, length: ("Report.final" as NSString).length))
        #expect(fixture.hostWindow?.firstResponder === editor)
    }

    @Test func foldersAndDotNamesSelectEverythingAndEmojiStemsUseUTF16Lengths() async throws {
        let fixture = try await BrowserFixture.make(settings: [AppSettings.Keys.viewShowHiddenItems.name: .bool(true)])
        fixture.folders(["v1.2"], in: "Documents")
        fixture.files([".env", "🎉 party.txt"], in: "Documents")
        try await fixture.open("Documents")
        for (name, length) in [("v1.2", 4), (".env", 4), ("🎉 party.txt", ("🎉 party" as NSString).length)] {
            let id = fixture.rowID(name)
            fixture.tab.selection.select(id)
            #expect(fixture.tab.rename.begin(item: id))
            let editor = try #require(try field(fixture).currentEditor())
            #expect(editor.selectedRange == NSRange(location: 0, length: length))
            fixture.tab.rename.cancel()
        }
    }

    @Test func commitSubmitsTheRenameAndAnnouncesIt() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        fixture.tab.rename.begin(item: id)
        let field = try field(fixture)
        field.stringValue = "renamed.txt"
        field.finish(.commit)
        try await eventuallyOnMain { !fixture.fakes.runner.submittedJobs.isEmpty }
        try await eventuallyOnMain { fixture.context.rename.lastAnnouncement != nil }
        #expect(fixture.context.rename.lastAnnouncement == LocalizationOverride.$language.withValue(nil) { loc("rename.renamedTo \("renamed.txt")") })
        #expect(!fixture.context.rename.isEditing)
        #expect(fixture.tab.rename.session == nil)
    }

    @Test func tabCommitsAndRenamesTheNextItemAndCancelRestoresTheName() async throws {
        let fixture = try await fixture()
        let first = fixture.rowID("b.txt")
        fixture.tab.selection.select(first)
        fixture.tab.rename.begin(item: first)
        try field(fixture).finish(.commitAndMoveNext)
        try await eventuallyOnMain { fixture.tab.rename.session?.itemID == fixture.rowID("c.txt") }
        await fixture.settle()
        let next = try field(fixture)
        #expect((next.superview as? NameCellView)?.item?.name == "c.txt")
        next.stringValue = "changed.txt"
        next.finish(.cancel)
        #expect(fixture.tab.rename.session == nil)
        #expect(fixture.context.rename.lastAnnouncement == loc("rename.cancelled"))
        #expect(fixture.fakes.runner.submittedJobs.isEmpty)
        let row = try #require(fixture.details?.tree.firstRow(of: fixture.rowID("c.txt")))
        let cell = try #require(fixture.outline.view(atColumn: 0, row: row, makeIfNecessary: false) as? NameCellView)
        #expect(!cell.nameLabel.isHidden)
        #expect(cell.nameLabel.stringValue == "c.txt")
    }

    @Test func anInvalidNameKeepsTheEditorOpenWithThePersistentBalloon() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        fixture.tab.rename.begin(item: id)
        let field = try field(fixture)
        #expect(field.balloon.displayDuration > .seconds(10))
        field.stringValue = String(repeating: "x", count: 300) + ".txt"
        field.finish(.commit)
        try await eventuallyOnMain { field.balloon.isShown }
        #expect(fixture.tab.rename.isEditing)
        #expect(fixture.context.rename.isEditing)
        #expect(fixture.fakes.runner.submittedJobs.isEmpty)
    }

    /// ↩ in the item list with the given settings: the command the view performs.
    private func returnKeyCommand(settings: [String: SettingValue]) async throws -> [CommandID] {
        let fixture = try await BrowserFixture.make(settings: settings)
        fixture.files(["a.txt"], in: "Documents")
        try await fixture.open("Documents")
        fixture.focusList()
        let recorder = fixture.record([.fileRename, .fileOpen])
        fixture.tab.selection.select(fixture.rowID("a.txt"))
        fixture.press(0x24, "\r")
        try await eventuallyOnMain { !recorder.commands.isEmpty }
        return recorder.commands
    }

    @Test func returnOpensWithTheWindowsDefaultsAndRenamesInTheFinderPreset() async throws {
        let defaults = try await returnKeyCommand(settings: [:])
        #expect(defaults == [.fileOpen])
        let off = try await returnKeyCommand(settings: [AppSettings.Keys.keyboardReturnKeyRenames.name: .bool(false)])
        #expect(off == [.fileOpen])
        // The Finder-compatible preset turns keyboard.returnKeyRenames on with its binding.
        let finder = try await returnKeyCommand(settings: [AppSettings.Keys.keyboardPreset.name: .string("finder")])
        #expect(finder == [.fileRename])
    }

    @Test func returnRenamesWhenTheSettingIsTurnedOnInTheWindowsPreset() async throws {
        // The view performs what the key binding registry assigns to ↩; KeyBindingRegistry's
        // resolver applies the preset-linked keyboard.returnKeyRenames, so turning the setting on
        // in the Windows preset moves ↩ to Rename (OPS-083).
        let commands = try await returnKeyCommand(settings: [AppSettings.Keys.keyboardReturnKeyRenames.name: .bool(true)])
        #expect(commands == [.fileRename])
    }

    /// Two plain clicks on the name of the only selected item, the second after the
    /// double-click interval (a slow second click).
    private func slowClicks(_ fixture: BrowserFixture, on name: String) throws {
        let point = try #require(fixture.namePoint(of: name))
        let start = ProcessInfo.processInfo.systemUptime
        fixture.click(at: point, timestamp: start)
        fixture.click(at: point, timestamp: start + 5)
        fixture.click(at: point, timestamp: start + 5.2)
    }

    @Test func aSlowSecondClickOnTheNameRenamesUnlessTheSettingIsOff() async throws {
        let fixture = try await fixture()
        try slowClicks(fixture, on: "b.txt")
        try await eventuallyOnMain { fixture.tab.rename.session?.itemID == fixture.rowID("b.txt") }
        fixture.tab.rename.cancel()
        await fixture.settle()
        try await fixture.set(false, for: AppSettings.Keys.accessibilityRenameByClickingName)
        try slowClicks(fixture, on: "c.txt")
        #expect(!fixture.context.selection.hasPendingRename)
        try await Task.sleep(for: .milliseconds(200))
        #expect(fixture.tab.rename.session == nil)
        #expect(fixture.selectedNames == ["c.txt"])
    }

    @Test func aDragFromTheNameNeverStartsARename() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("b.txt")
        let start = ProcessInfo.processInfo.systemUptime
        let selection = fixture.context.selection
        // First click selects; the second (slow) press becomes a drag instead of a release.
        _ = selection.mouseDown(hit: .item(id, .name), modifiers: [], clickCount: 1, timestamp: start)
        selection.mouseUp(hit: .item(id, .name), modifiers: [], clickCount: 1, timestamp: start)
        let plan = selection.mouseDown(hit: .item(id, .name), modifiers: [], clickCount: 1, timestamp: start + 0.2)
        #expect(plan == .dragCandidate(id))
        selection.dragDidStart()
        #expect(!selection.hasPendingRename)
        try await Task.sleep(for: .milliseconds(200))
        #expect(fixture.tab.rename.session == nil)
    }

    @Test func f2WhileEditingDoesNothing() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let field = try field(fixture)
        let editor = try #require(field.currentEditor() as? FileNameFieldEditor)
        editor.feedback = {}
        editor.insertText("x", replacementRange: NSRange(location: 0, length: 1))
        let typed = editor.string
        // F2 reaches the field editor (the item view never sees it while a field edits).
        let f2 = fixture.key(0x78, String(Character(UnicodeScalar(NSF2FunctionKey) ?? " ")), modifiers: .function)
        editor.keyDown(with: f2)
        // F2 through the menu while the rename runs keeps the same session and editor.
        _ = fixture.tab.rename.begin(item: id)
        await fixture.settle()
        #expect(fixture.context.rename.field === field)
        #expect(field.currentEditor() === editor)
        #expect(editor.string == typed)
        #expect(fixture.tab.rename.session?.itemID == id)
        fixture.tab.rename.cancel()
    }

    @Test func typingInTheRenameFieldLeavesTheFileHistoryAlone() async throws {
        final class Delegate: NSObject, NSWindowDelegate {
            let undoManager: UndoManager
            init(_ undoManager: UndoManager) { self.undoManager = undoManager }
            func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { undoManager }
        }
        let fixture = try await fixture()
        let delegate = Delegate(fixture.app.undo.undoManager)
        fixture.hostWindow?.delegate = delegate
        defer { fixture.hostWindow?.delegate = nil }
        let canUndo = fixture.app.undo.canUndo
        let actionName = fixture.app.undo.undoActionName
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        #expect(fixture.tab.rename.begin(item: id))
        let editor = try #require(try field(fixture).currentEditor() as? FileNameFieldEditor)
        editor.insertText("typed", replacementRange: NSRange(location: 0, length: 1))
        editor.deleteBackward(nil)
        await fixture.settle()
        #expect(editor.undoManager === editor.textUndoHistory)
        #expect(fixture.app.undo.canUndo == canUndo)
        #expect(fixture.app.undo.undoActionName == actionName)
        #expect(!fixture.app.undo.undoManager.canUndo)
        fixture.tab.rename.cancel()
    }

    @Test func aRenameOfAnItemTheLayoutDoesNotShowYetOpensTheEditorWithItsRow() async throws {
        let fixture = try await fixture()
        let controller = try #require(fixture.controller)
        let details = try #require(fixture.details)
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        // The layout has not shown the item yet (a just-created folder, OPS-095).
        details.tree.rebuild(snapshot: .empty, collapsedGroups: [])
        #expect(fixture.tab.rename.begin(item: id))
        #expect(fixture.context.rename.field == nil)
        #expect(controller.pendingRenameID == id)
        details.reloadAll()
        try await eventuallyOnMain { fixture.context.rename.field != nil }
        let field = try field(fixture)
        #expect((field.superview as? NameCellView)?.item?.id == id)
        #expect(field.currentEditor()?.string == "b.txt")
        #expect(controller.pendingRenameID == nil)
        fixture.tab.rename.cancel()
    }

    @Test func aNewFolderGetsTheEditorAsSoonAsItAppears() async throws {
        let fixture = try await fixture()
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        let added = fixture.fileSystem.addFolder(fixture.home + "/Documents/New folder")
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [added.url]), in: fixture.home + "/Documents")
        try await eventuallyOnMain { fixture.tab.contents.item(withID: added.id) != nil }
        fixture.tab.selection.select(added.id)
        #expect(fixture.tab.rename.begin(item: added.id))
        try await eventuallyOnMain { fixture.context.rename.field?.currentEditor() != nil }
        let field = try field(fixture)
        #expect((field.superview as? NameCellView)?.item?.id == added.id)
        #expect(field.currentEditor()?.selectedRange == NSRange(location: 0, length: ("New folder" as NSString).length))
        fixture.tab.rename.cancel()
    }

    @Test func externalChangesWaitUntilTheEditorCloses() async throws {
        let fixture = try await fixture()
        let id = fixture.rowID("b.txt")
        fixture.tab.selection.select(id)
        fixture.tab.rename.begin(item: id)
        let details = try #require(fixture.details)
        let reloads = details.reloadCount
        try await eventuallyOnMain { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents") > 0 }
        fixture.tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)] }
        await fixture.settle()
        #expect(details.reloadCount == reloads)
        #expect(try field(fixture).currentEditor() != nil)
        fixture.tab.rename.cancel()
        await fixture.settle()
        #expect(details.reloadCount > reloads)
        #expect(fixture.rowNames.first == "Report.final.docx" || fixture.rowNames.first == "c.txt")
    }
}
