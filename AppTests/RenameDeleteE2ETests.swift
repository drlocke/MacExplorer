import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Renaming, moving to the Trash, restoring and deleting permanently through the real command
    /// paths: F2 and ⌘⌫ as menu key equivalents, the inline editor's field editor, the fixture's
    /// Trash folder (never the user's Trash) and the recording dialog presenter for the
    /// confirmations (OPS-075, OPS-076, OPS-083, OPS-085, OPS-089, OPS-091, DEV-099).
    @Suite(.timeLimit(.minutes(2))) struct RenameDeleteE2ETests {
        /// The fixture's Trash folder.
        static func trashFolder(of fixture: AppTestFixture) throws -> URL {
            try #require(fixture.environment.configuration.trashFolder)
        }

        /// OPS-083, OPS-085: F2 opens the editor on the focused item; ↩ commits the new name.
        @Test func f2RenamesTheFocusedItem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Rename")
            let file = try fixture.file("Documents/Rename/draft.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([file], in: tab)
            // Under the full parallel run the row can be realized after F2's rename gave up
            // waiting for it; wait for the row first, then for the editor with a load-aware
            // deadline.
            try await fixture.waitUntilShown([file], in: tab)
            try await fixture.focusItemList(of: tab)
            try await fixture.press(KeyCharacters.f2, keyCode: KeyCode.f2, modifiers: .function, in: window)
            try await fixture.waitForInlineEditor(in: window)
            let editor = try fixture.fieldEditor(of: window)
            #expect(editor.string == "draft.txt")
            #expect(editor.selectedRange() == NSRange(location: 0, length: 5), "the stem is selected, not the extension")
            try fixture.typeAndCommit("final.txt", in: window)
            try await fixture.waitForNames(["final.txt"], in: folder, timeout: MachineLoad.patient(.seconds(10)))
            try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(5)), "the renamed item stays selected") {
                tab.selection.selectedIDs == [ItemID(url: folder.appending(component: "final.txt"))]
            }
        }

        /// OPS-085: ⎋ keeps the old name.
        @Test func escapeCancelsTheRename() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Keep")
            let file = try fixture.file("Documents/Keep/keep.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([file], in: tab)
            try await fixture.focusItemList(of: tab)
            _ = await fixture.environment.menuTarget.perform(.fileRename)?.value
            try await fixture.waitForInlineEditor(in: window)
            let editor = try fixture.fieldEditor(of: window)
            editor.insertText("other", replacementRange: editor.selectedRange())
            editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            await settle(200)
            #expect(fixture.namesOnDisk(in: folder) == ["keep.txt"])
        }

        /// OPS-089: renaming onto an existing name asks through the presenter; Cancel changes
        /// nothing.
        @Test func aNameConflictAsksAndCancelKeepsBothFiles() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Conflict")
            let file = try fixture.file("Documents/Conflict/a.txt")
            try fixture.file("Documents/Conflict/b.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([file], in: tab)
            // Reported to ExplorerBrowserUI (crash): DetailsViewController rebuilds its tree
            // before NSOutlineView.beginUpdates(); the first beginUpdates of the outline switches
            // its header to view-based and tiles the table with the old row count, so the row
            // change of the conflict (the renamed row briefly shares the other row's name) ends
            // in "Index out of range" in outlineView(_:child:ofItem:). The window is drawn and
            // the outline makes that switch with consistent rows first, so this test checks the
            // conflict, not the reported crash.
            let nsWindow = try #require(try fixture.assembly(of: window).window)
            nsWindow.layoutIfNeeded()
            nsWindow.displayIfNeeded()
            let browser = try #require(tab.browserView as? NSViewController)
            for outline in descendants(of: browser.view, ofType: NSOutlineView.self) {
                outline.beginUpdates()
                outline.endUpdates()
            }
            await settle(20)
            try await fixture.focusItemList(of: tab)
            _ = await fixture.environment.menuTarget.perform(.fileRename)?.value
            try await fixture.waitForInlineEditor(in: window)
            fixture.dialogs.renameConflictChoice = .cancel
            try fixture.typeAndCommit("b.txt", in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "the conflict is asked") { fixture.dialogs.callNames.contains("resolveRenameConflict") }
            await settle(200)
            #expect(fixture.namesOnDisk(in: folder) == ["a.txt", "b.txt"])
        }

        /// OPS-091: F2 on several items renames them all to "Name (n)" in view order, keeping
        /// their extensions; one ⌘Z restores every name.
        @Test func renamingSeveralItemsNumbersThemAndUndoRestoresAll() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Pictures/Trip")
            let files = try ["c.jpg", "a.jpg", "b.png"].map { try fixture.file("Pictures/Trip/\($0)") }
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: true)] }
            try await eventuallyOnMain(timeout: .seconds(5), "sorted by name") { tab.listedNames == ["a.jpg", "b.png", "c.jpg"] }
            try await fixture.select(files, in: tab)
            try await fixture.focusItemList(of: tab)
            _ = await fixture.environment.menuTarget.perform(.fileRename)?.value
            try await fixture.waitForInlineEditor(in: window)
            try fixture.typeAndCommit("Page", in: window)
            try await fixture.waitForNames(["Page (1).jpg", "Page (2).png", "Page (3).jpg"], in: folder)
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "the rename can be undone") { fixture.app.undo.canUndo }
            _ = await fixture.environment.menuTarget.perform(.editUndo)?.value
            try await fixture.waitForNames(["a.jpg", "b.png", "c.jpg"], in: folder)
        }

        /// File ▸ Batch Rename… applies the names the sheet returns.
        @Test func batchRenameAppliesTheSheetsNames() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Batch")
            let one = try fixture.file("Documents/Batch/one.txt")
            let two = try fixture.file("Documents/Batch/two.txt")
            let (_, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([one, two], in: tab)
            fixture.dialogs.bulkRenameResult = BulkRenameResult(renames: [BatchRenameEntry(url: one, newName: "2026-01 one.txt"),
                                                                          BatchRenameEntry(url: two, newName: "2026-01 two.txt")], rules: [])
            _ = await fixture.environment.menuTarget.perform(.fileBatchRename)?.value
            #expect(fixture.dialogs.callNames.contains("bulkRename"))
            try await fixture.waitForNames(["2026-01 one.txt", "2026-01 two.txt"], in: folder)
        }

        /// OPS-075: ⌘⌫ moves the selection to the (fixture) Trash without a dialog, selects the
        /// next item and ⌘Z restores it.
        @Test func commandDeleteMovesToTheTrashAndUndoRestores() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let trash = try Self.trashFolder(of: fixture)
            let folder = try fixture.folder("Documents/Delete")
            let files = try (1...6).map { try fixture.file("Documents/Delete/item\($0).txt") }
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await eventuallyOnMain(timeout: .seconds(5), "listed") { tab.listedNames.count == 6 }
            try await fixture.select([files[2], files[3]], in: tab)
            #expect(tab.selection.focusedItem?.name == "item3.txt")
            try await fixture.press(KeyCharacters.delete, keyCode: KeyCode.delete, modifiers: .command, in: window)
            try await fixture.waitForNames(["item1.txt", "item2.txt", "item5.txt", "item6.txt"], in: folder)
            #expect(Set(fixture.namesOnDisk(in: trash)) == ["item3.txt", "item4.txt"], "the items are in the fixture's Trash")
            #expect(!fixture.dialogs.callNames.contains("confirmDelete"), "Move to Trash does not ask by default")
            // VIEW-193, OPS-075: the focus moves to the next remaining item, which becomes
            // selected, once the listing no longer has the trashed items.
            try await eventuallyOnMain(timeout: .seconds(5), "the trashed items leave the list (\(tab.listedNames))") {
                tab.listedNames == ["item1.txt", "item2.txt", "item5.txt", "item6.txt"]
            }
            // The item after the removed ones takes the selection and the focus (the Details
            // view's row removal leaves the trashed items to the contents change's rule).
            try await eventuallyOnMain(timeout: .seconds(5), "the next item is selected (\(tab.selection.selectedItems.map(\.name)))") {
                tab.selection.selectedItems.map(\.name) == ["item5.txt"]
            }
            #expect(tab.selection.focusedItem?.name == "item5.txt")
            #expect(tab.selection.selectedItems.map(\.name) == ["item5.txt"])
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "undo is offered") { fixture.app.undo.canUndo }
            _ = await fixture.environment.menuTarget.perform(.editUndo)?.value
            try await fixture.waitForNames((1...6).map { "item\($0).txt" }, in: folder)
            #expect(fixture.namesOnDisk(in: trash).isEmpty)
        }

        /// DEV-099: an item trashed by MacExplorer is listed in the Trash and Restore puts it
        /// back into its original folder.
        @Test func restoreFromTheTrashReturnsTheItem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Original")
            let file = try fixture.file("Documents/Original/memo.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([file], in: tab)
            try await fixture.press(KeyCharacters.delete, keyCode: KeyCode.delete, modifiers: .command, in: window)
            try await fixture.waitForNames([], in: folder)
            try await fixture.waitForOperations()
            _ = await tab.navigate(to: .trash)
            try await fixture.waitUntilLoaded(tab)
            try await eventuallyOnMain(timeout: .seconds(10), "the Trash lists the item") { tab.listedNames.contains("memo.txt") }
            let trashed = try #require(tab.contents.snapshot.items.first { $0.name == "memo.txt" })
            tab.selection.setSelection([trashed.id])
            #expect(fixture.app.dispatcher.state(of: .trashRestore, in: try #require(fixture.environment.menuTarget.context())).isEnabled)
            _ = await fixture.environment.menuTarget.perform(.trashRestore)?.value
            try await fixture.waitForNames(["memo.txt"], in: folder)
        }

        /// OPS-076: ⌥⌘⌫ always asks; Cancel keeps the item, Delete removes it for good (not to
        /// the Trash) and leaves the undo history alone.
        @Test func deletePermanentlyAsksAndRemovesTheItem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let trash = try Self.trashFolder(of: fixture)
            let folder = try fixture.folder("Documents/Gone")
            let file = try fixture.file("Documents/Gone/secret.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([file], in: tab)
            fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
            try await fixture.press(KeyCharacters.delete, keyCode: KeyCode.delete, modifiers: [.command, .option], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "the confirmation is asked") { fixture.dialogs.callNames.contains("confirmDelete") }
            await settle(200)
            #expect(fixture.namesOnDisk(in: folder) == ["secret.txt"], "Cancel keeps the item")
            let undoDepth = fixture.app.undo.undoStack.count
            fixture.dialogs.reset()
            fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: true)
            try await fixture.select([file], in: tab)
            try await fixture.press(KeyCharacters.delete, keyCode: KeyCode.delete, modifiers: [.command, .option], in: window)
            try await fixture.waitForNames([], in: folder)
            try await fixture.waitForOperations()
            #expect(fixture.dialogs.callNames.contains("confirmDelete"))
            #expect(fixture.namesOnDisk(in: trash).isEmpty, "a permanent delete never goes to the Trash")
            #expect(fixture.app.undo.undoStack.count == undoDepth, "a permanent delete adds no undo step")
        }

        /// OPS-095: New Folder (⇧⌘N) creates "New Folder" and opens its name for editing.
        @Test func newFolderCreatesAndStartsRenaming() async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "en"
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Fresh")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.focusItemList(of: tab)
            try await fixture.press("n", keyCode: KeyCode.n, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "a new folder appears (\(fixture.dialogs.callNames), \(fixture.app.dispatcher.recentCommands.suffix(3)))") {
                fixture.namesOnDisk(in: folder).count == 1
            }
            #expect(fixture.namesOnDisk(in: folder) == ["New folder"], "Windows 11 names it “New folder”")
            let created = ItemID(url: folder.appending(component: "New folder", directoryHint: .isDirectory))
            try await eventuallyOnMain(timeout: .seconds(10), "the new folder is selected") { tab.selection.selectedIDs == [created] }
            #expect(tab.selection.selectedItems.map(\.name) == ["New folder"])
            // OPS-095, OPS-096, OPS-100: the inline editor opens on the new row as soon as it exists.
            try await eventuallyOnMain(timeout: .seconds(10), "the new folder is being renamed in the inline editor") {
                tab.rename.isEditing && (try? fixture.assembly(of: window).window?.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            #expect(tab.rename.isEditing, "the model starts renaming the new folder")
            let editor = try fixture.fieldEditor(of: window)
            #expect(editor.string == "New folder", "the inline editor edits the new folder's name")
            #expect(await tab.rename.commit("Projects") == .done)
            try await fixture.waitForNames(["Projects"], in: folder)
        }

        /// OPS-095: clicking the command bar's New button (a real mouse-down and mouse-up) creates
        /// the folder and its name stays open for editing, also after the folder's later updates.
        @Test(arguments: [ViewLayout.details, .list, .tiles, .content, .mediumIcons])
        func clickingNewKeepsTheNewFoldersNameOpen(_ layout: ViewLayout) async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "en"
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            let folder = try fixture.folder("Documents/Clicked")
            _ = try fixture.file("Documents/Clicked/existing.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            tab.updateView { $0.layout = layout }
            try await fixture.waitUntilLoaded(tab)
            try await fixture.waitUntilShown([folder.appending(component: "existing.txt")], in: tab)
            let controller = try fixture.assembly(of: window).controller
            let button = try #require(controller.panes.commandBar.button(for: .fileNewMenu), "the command bar shows New")
            let nsWindow = try #require(button.window)
            let point = button.convert(NSPoint(x: 12, y: button.bounds.midY), to: nil)
            func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: nsWindow.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            }
            // The button's tracking loop reads the mouse-up from the queue.
            NSApp.postEvent(try mouse(.leftMouseUp), atStart: false)
            nsWindow.sendEvent(try mouse(.leftMouseDown))
            try await eventuallyOnMain(timeout: .seconds(10), "a new folder appears") { fixture.namesOnDisk(in: folder).contains("New folder") }
            try await eventuallyOnMain(timeout: .seconds(10), "the new folder is being renamed in the inline editor") {
                tab.rename.isEditing && (nsWindow.firstResponder as? NSTextView)?.isFieldEditor == true
            }
            // Folder events, metadata and size updates of the new row arrive afterwards.
            await settle(3_000)
            #expect(tab.rename.isEditing, "the rename is still running")
            #expect((nsWindow.firstResponder as? NSTextView)?.isFieldEditor == true, "the editor keeps the keyboard focus")
            #expect(fixture.namesOnDisk(in: folder).sorted() == ["New folder", "existing.txt"])
        }
    }
}
