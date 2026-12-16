import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Copy, cut and paste of files through the real command path: menu key equivalents sent with
    /// `NSApp.sendEvent`, nil-targeted standard actions, the application delegate's fallback, the
    /// dispatcher, the file clipboard (on a private pasteboard) and the operation engine
    /// (OPS-001 … OPS-005, OPS-009, OPS-011, OPS-014, MENUS-G10). Conflicts are answered by the
    /// fixture's recording dialog presenter; undo moves items to the fixture's Trash folder.
    @Suite(.timeLimit(.minutes(2))) struct CutCopyPasteE2ETests {
        @Test func copyAndPasteWithTheKeyboardCopiesTheFile() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            fixture.installMainMenu()
            let source = try fixture.folder("Documents/Source")
            let destination = try fixture.folder("Documents/Destination")
            let report = try fixture.file("Documents/Source/Report.txt", contents: "numbers")
            let window = try await fixture.openWindow(at: source)
            try fixture.makeKey(window)
            let tab = try #require(window.activeTab)
            tab.selection.setSelection([ItemID(url: report)])
            try fixture.sendKey("c", keyCode: 8, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌘C writes the pasteboard") { fixture.app.clipboard.canPaste }
            #expect(fixture.pasteboard.pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] == [report])
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            try fixture.sendKey("v", keyCode: 9, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(10), "the copy arrives") {
                FileManager.default.fileExists(atPath: destination.appending(component: "Report.txt").path)
            }
            #expect(FileManager.default.fileExists(atPath: report.path), "a copy keeps the original")
            #expect(try String(contentsOf: destination.appending(component: "Report.txt"), encoding: .utf8) == "numbers")
        }

        @Test func cutAndPasteWithTheKeyboardMovesTheFile() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            fixture.installMainMenu()
            let source = try fixture.folder("Documents/A")
            let destination = try fixture.folder("Documents/B")
            let item = try fixture.file("Documents/A/Plan.txt")
            let window = try await fixture.openWindow(at: source)
            try fixture.makeKey(window)
            let tab = try #require(window.activeTab)
            tab.selection.setSelection([ItemID(url: item)])
            try fixture.sendKey("x", keyCode: 7, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "⌘X marks a pending cut") { fixture.app.clipboard.hasPendingCut }
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            try fixture.sendKey("v", keyCode: 9, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(10), "the move arrives") {
                FileManager.default.fileExists(atPath: destination.appending(component: "Plan.txt").path) && !FileManager.default.fileExists(atPath: item.path)
            }
            try await eventuallyOnMain(timeout: .seconds(5), "the cut ends") { !fixture.app.clipboard.hasPendingCut }
        }

        @Test func pastingIntoTheSameFolderUsesWindowsCopyNames() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            fixture.installMainMenu()
            let folder = try fixture.folder("Documents/Same")
            let item = try fixture.file("Documents/Same/Notes.txt")
            let window = try await fixture.openWindow(at: folder)
            try fixture.makeKey(window)
            try #require(window.activeTab).selection.setSelection([ItemID(url: item)])
            try fixture.sendKey("c", keyCode: 8, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            try fixture.sendKey("v", keyCode: 9, modifiers: .command, to: window)
            await fixture.waitForDispatch()
            try await eventuallyOnMain(timeout: .seconds(10), "the duplicate arrives") {
                (try? FileManager.default.contentsOfDirectory(atPath: folder.path).count) == 2
            }
            let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            #expect(names.contains("Notes.txt"))
            #expect(names.contains { $0.hasPrefix("Notes - ") && $0.hasSuffix(".txt") }, "Windows copy naming: \(names)")
        }

        /// OPS-001: ⌘C with three files writes exactly three file URLs and the copy marker; the
        /// files stay where they are.
        @Test func copyWritesTheFileURLsAndTheCopyMarker() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Three")
            let files = try ["a.txt", "b.txt", "c.txt"].map { try fixture.file("Documents/Three/\($0)") }
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select(files, in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            let board = fixture.pasteboard.pasteboard
            let urls = try #require(board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])
            #expect(Set(urls.map(\.lastPathComponent)) == ["a.txt", "b.txt", "c.txt"])
            #expect(fixture.pasteboardMarker == "copy")
            #expect(fixture.namesOnDisk(in: folder) == ["a.txt", "b.txt", "c.txt"])
            #expect(!fixture.app.clipboard.hasPendingCut)
        }

        /// OPS-002, OPS-003, OPS-004: ⌘X marks the items (ghosted, marker `move`); ⌘V in another
        /// folder moves them (same inode), empties the pasteboard and disables Paste.
        @Test func cutMarksTheItemsAndPasteMovesThem() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let source = try fixture.folder("Documents/From")
            let destination = try fixture.folder("Documents/To")
            let one = try fixture.file("Documents/From/one.txt")
            let two = try fixture.file("Documents/From/two.txt")
            let inode = try #require(try FileManager.default.attributesOfItem(atPath: one.path)[.systemFileNumber] as? Int)
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([one, two], in: tab)
            try await fixture.press("x", keyCode: KeyCode.x, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "cut pending") { fixture.app.clipboard.hasPendingCut }
            #expect(fixture.pasteboardMarker == "move")
            #expect(fixture.app.clipboard.isCut(ItemID(url: one)) && fixture.app.clipboard.isCut(ItemID(url: two)))
            #expect(fixture.namesOnDisk(in: source) == ["one.txt", "two.txt"], "nothing moves before Paste")
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await fixture.waitForNames(["one.txt", "two.txt"], in: destination)
            try await fixture.waitForNames([], in: source)
            let moved = try #require(try FileManager.default.attributesOfItem(atPath: destination.appending(component: "one.txt").path)[.systemFileNumber] as? Int)
            #expect(moved == inode, "a move on the same volume keeps the inode")
            try await eventuallyOnMain(timeout: .seconds(5), "the cut ends") { !fixture.app.clipboard.hasPendingCut && !fixture.app.clipboard.canPaste }
            // OPS-011: the pasted items are selected.
            try await eventuallyOnMain(timeout: .seconds(5), "the pasted items are selected") {
                Set(tab.selection.selectedIDs) == [ItemID(url: destination.appending(component: "one.txt")), ItemID(url: destination.appending(component: "two.txt"))]
            }
        }

        /// OPS-003: ⎋ in the item list with a pending cut ends the ghosting without touching the
        /// pasteboard; a following ⌘V copies.
        @Test func escapeCancelsAPendingCutAndPasteThenCopies() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let source = try fixture.folder("Documents/Keep")
            let destination = try fixture.folder("Documents/Elsewhere")
            let item = try fixture.file("Documents/Keep/keep.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([item], in: tab)
            try await fixture.press("x", keyCode: KeyCode.x, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "cut pending") { fixture.app.clipboard.hasPendingCut }
            let changeCount = fixture.pasteboard.pasteboard.changeCount
            try await fixture.focusItemList(of: tab)
            try fixture.pressInWindow(KeyCharacters.escape, keyCode: KeyCode.escape, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "⎋ ends the cut") { !fixture.app.clipboard.hasPendingCut }
            #expect(!fixture.app.clipboard.isCut(ItemID(url: item)))
            #expect(fixture.pasteboard.pasteboard.changeCount == changeCount, "⎋ does not write the pasteboard")
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await fixture.waitForNames(["keep.txt"], in: destination)
            #expect(fixture.namesOnDisk(in: source) == ["keep.txt"], "after ⎋ the paste copies")
        }

        /// OPS-005: three pastes of a copy into its own folder make Windows copy names, without a
        /// conflict dialog.
        @Test func threePastesIntoTheSameFolderUseNumberedCopyNames() async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "en"
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Reports")
            let report = try fixture.file("Documents/Reports/Report.docx")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([report], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            var expected = ["Report.docx"]
            for name in ["Report - Copy.docx", "Report - Copy (2).docx", "Report - Copy (3).docx"] {
                try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
                expected.append(name)
                try await fixture.waitForNames(expected, in: folder)
                try await fixture.waitForOperations()
            }
            #expect(!fixture.dialogs.callNames.contains("resolveConflicts"), "copies into the same folder never ask")
        }

        /// Copy in one window, paste in a tab of another window; cut in one tab and paste in
        /// another tab of the same window.
        @Test func pastingWorksAcrossTabsAndWindows() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let first = try fixture.folder("Documents/First")
            let second = try fixture.folder("Documents/Second")
            let third = try fixture.folder("Documents/Third")
            let letter = try fixture.file("Documents/First/letter.txt")
            let (windowA, tabA) = try await fixture.openKeyWindow(at: first)
            try await fixture.select([letter], in: tabA)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: windowA)
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            let (windowB, _) = try await fixture.openKeyWindow(at: second)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: windowB)
            try await fixture.waitForNames(["letter.txt"], in: second)
            #expect(fixture.namesOnDisk(in: first) == ["letter.txt"])
            // Cut in window A's tab, paste in a second tab of window A.
            try fixture.makeKey(windowA)
            try await fixture.select([letter], in: tabA)
            try await fixture.press("x", keyCode: KeyCode.x, modifiers: .command, in: windowA)
            try await eventuallyOnMain(timeout: .seconds(5), "cut pending") { fixture.app.clipboard.hasPendingCut }
            let other = windowA.openTab(at: .appFolder(third))
            try await fixture.waitUntilLoaded(other)
            #expect(windowA.activeTab === other)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: windowA)
            try await fixture.waitForNames(["letter.txt"], in: third)
            try await fixture.waitForNames([], in: first)
        }

        /// OPS-060 ff.: a paste onto an existing name asks through the dialog presenter; Replace,
        /// Keep Both and Skip do what they say.
        @Test func pasteConflictsAreAnsweredThroughTheDialogPresenter() async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "en"
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let source = try fixture.folder("Documents/New")
            let destination = try fixture.folder("Documents/Old")
            let fresh = try fixture.file("Documents/New/plan.txt", contents: "new")
            try fixture.file("Documents/Old/plan.txt", contents: "old")
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([fresh], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            let target = destination.appending(component: "plan.txt")

            fixture.dialogs.conflictAnswer = { ConflictAnswer.all(.skip, for: $0) }
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "the conflict is asked") { fixture.dialogs.callNames.contains("resolveConflicts") }
            try await fixture.waitForOperations()
            #expect(try String(contentsOf: target, encoding: .utf8) == "old", "Skip keeps the existing file")

            fixture.dialogs.reset()
            fixture.dialogs.conflictAnswer = { ConflictAnswer.all(.keepBoth, for: $0) }
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await fixture.waitForNames(["plan (2).txt", "plan.txt"], in: destination)
            try await fixture.waitForOperations()
            #expect(try String(contentsOf: destination.appending(component: "plan (2).txt"), encoding: .utf8) == "new")

            fixture.dialogs.reset()
            fixture.dialogs.conflictAnswer = { ConflictAnswer.all(.replace, for: $0) }
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(10), "Replace writes the new content") { (try? String(contentsOf: target, encoding: .utf8)) == "new" }
            #expect(fixture.dialogs.callNames.contains("resolveConflicts"))
        }

        /// OPS-106: ⌘Z takes a paste back (the copy goes to the Trash) and ⇧⌘Z does it again.
        @Test func undoAndRedoOfAPaste() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let source = try fixture.folder("Documents/Here")
            let destination = try fixture.folder("Documents/There")
            let item = try fixture.file("Documents/Here/draft.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([item], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await fixture.waitForNames(["draft.txt"], in: destination)
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "the paste can be undone") { fixture.app.undo.canUndo }
            try await fixture.press("z", keyCode: KeyCode.z, modifiers: .command, in: window)
            try await fixture.waitForNames([], in: destination)
            #expect(fixture.namesOnDisk(in: source) == ["draft.txt"], "undoing a copy removes only the copy")
            try await fixture.waitForOperations()
            try await eventuallyOnMain(timeout: .seconds(5), "the undo can be redone") { fixture.app.undo.canRedo }
            try await fixture.press("z", keyCode: KeyCode.z, modifiers: [.command, .shift], in: window)
            try await fixture.waitForNames(["draft.txt"], in: destination)
        }

        /// OPS-004, OPS-010: file URLs written by another app (Finder, no marker) paste as a copy
        /// with ⌘V and as a move with ⌥⌘V (Move Item Here).
        @Test func finderContentPastesAsCopyAndMovesWithOption() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let source = try fixture.folder("Documents/FinderSide")
            let destination = try fixture.folder("Documents/ExplorerSide")
            let copied = try fixture.file("Documents/FinderSide/copied.txt")
            let moved = try fixture.file("Documents/FinderSide/moved.txt")
            let (window, _) = try await fixture.openKeyWindow(at: destination)
            let board = fixture.pasteboard.pasteboard
            board.clearContents()
            board.writeObjects([copied as NSURL])
            fixture.app.clipboard.checkPasteboard(announcing: false)
            try await eventuallyOnMain(timeout: .seconds(5), "the Finder content is pasteable") { fixture.app.clipboard.canPaste }
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: .command, in: window)
            try await fixture.waitForNames(["copied.txt"], in: destination)
            #expect(fixture.namesOnDisk(in: source).contains("copied.txt"), "⌘V of Finder content copies")
            try await fixture.waitForOperations()
            board.clearContents()
            board.writeObjects([moved as NSURL])
            fixture.app.clipboard.checkPasteboard(announcing: false)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: [.command, .option], in: window)
            try await fixture.waitForNames(["copied.txt", "moved.txt"], in: destination)
            try await fixture.waitForNames(["copied.txt"], in: source)
        }

        /// OPS-009: ⌃⌘V after a copy creates "Name - Alias", which resolves to the original.
        @Test func pasteAliasCreatesAnAliasToTheOriginal() async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "en"
            defer { LocalizationOverride.globalLanguage = previous }
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let source = try fixture.folder("Documents/Originals")
            let destination = try fixture.folder("Documents/Aliases")
            let report = try fixture.file("Documents/Originals/Report.pdf")
            let (window, tab) = try await fixture.openKeyWindow(at: source)
            try await fixture.select([report], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: .command, in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "copied") { fixture.app.clipboard.canPaste }
            _ = await tab.navigate(to: .appFolder(destination))
            try await fixture.waitUntilLoaded(tab)
            try await fixture.press("v", keyCode: KeyCode.v, modifiers: [.command, .control], in: window)
            try await fixture.waitForNames(["Report.pdf - Alias"], in: destination)
            let alias = destination.appending(component: "Report.pdf - Alias")
            let resolved = try URL(resolvingAliasFileAt: alias)
            #expect(resolved.resolvingSymlinksInPath().path == report.resolvingSymlinksInPath().path)
        }

        /// OPS-014: ⇧⌘C copies the quoted path of one item and one quoted path per line for
        /// several; only text goes to the pasteboard.
        @Test func copyAsPathWritesQuotedPaths() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.prepareKeyboard()
            let folder = try fixture.folder("Documents/Paths")
            let spaced = try fixture.file("Documents/Paths/My File.txt")
            let other = try fixture.file("Documents/Paths/other.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: folder)
            try await fixture.select([spaced], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: [.command, .shift], in: window)
            let board = fixture.pasteboard.pasteboard
            try await eventuallyOnMain(timeout: .seconds(5), "the path is copied") { board.string(forType: .string) == "\"\(spaced.path)\"" }
            #expect(board.types?.contains(.fileURL) != true, "Copy as Path writes text only")
            try await fixture.select([spaced, other], in: tab)
            try await fixture.press("c", keyCode: KeyCode.c, modifiers: [.command, .shift], in: window)
            try await eventuallyOnMain(timeout: .seconds(5), "both paths are copied") {
                board.string(forType: .string)?.split(separator: "\n").count == 2
            }
        }

        @Test func textFieldsKeepTheirOwnClipboardActions() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            fixture.installMainMenu()
            let window = try await fixture.openWindow(at: fixture.home)
            try fixture.makeKey(window)
            let chrome = try fixture.assembly(of: window).controller
            chrome.focusAddressBar(editing: true, text: "/Users/alex")
            await settle()
            let nsWindow = try #require(chrome.window)
            let editor = try #require(nsWindow.firstResponder as? NSTextView)
            #expect(editor.isFieldEditor)
            #expect(fixture.environment.menuTarget.focusScope(in: window) == .addressField)
            let move = try #require(fixture.menuBuilderItem(.editMoveItemHere))
            #expect(!fixture.environment.editActions.validate(move), "Move Item Here is disabled while a text field edits")
            var responder: NSResponder? = nsWindow.firstResponder
            while let current = responder, !current.responds(to: #selector(NSText.copy(_:))) { responder = current.nextResponder }
            #expect(responder === editor, "Copy acts on the field editor while it edits")
        }
    }
}

extension AppTestFixture {
    /// The clipboard marker (`copy` or `move`) of the private pasteboard, on whichever item
    /// carries it.
    var pasteboardMarker: String? {
        pasteboard.pasteboard.pasteboardItems?.lazy.compactMap { $0.string(forType: FileClipboard.markerType) }.first
    }

    /// The installed menu bar's item of a command.
    func menuBuilderItem(_ command: CommandID) -> NSMenuItem? {
        menuBuilder?.items(for: command).first
    }
}
