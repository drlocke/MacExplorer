import AppKit
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSearch
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Cut, Copy, Paste and the path commands (OPS-001 … OPS-016, NAV-G003, A11Y-G121).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct ClipboardCommandHandlerTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "My File.txt", "a.b.txt"], in: "Documents")
        fixture.folder("Documents/Folder")
        fixture.folder("Target")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    private var pasteboard: (CommandFixture) -> NSPasteboard { { $0.testPasteboard.pasteboard } }

    // MARK: OPS-001, OPS-002

    @Test func copyWritesTheItemsAndTitlesNameThem() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.editCopy).isEnabled)
        try await fixture.select(["Documents/a.txt"], in: tab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editCopy, in: fixture.context()) == "Copy “a.txt”") }
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.editCopy, in: fixture.context()) == "„a.txt“ kopieren") }
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/Folder"], in: tab)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editCopy, in: fixture.context()) == "Copy 3 Items") }
        #expect(fixture.app.dispatcher.state(of: .editCopy, in: fixture.context(surface: .commandBar)).title == nil, "the command bar keeps its label")
        #expect(await fixture.perform(.editCopy) == .performed)
        let urls = pasteboard(fixture).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        #expect(urls.count == 3)
        #expect(fixture.app.clipboard.lastOperation == .copy)
    }

    /// The file URLs on the test pasteboard, canonicalized like the fixture paths.
    private func pastedPaths(_ fixture: CommandFixture) -> [String] {
        let urls = pasteboard(fixture).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map(\.commandPath)
    }

    /// OPS-001: results of a search are copied with their real file URLs.
    @Test func copyFromSearchResultsWritesTheRealFiles() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.files(["deep.txt"], in: "Documents/Folder")
        await tab.search.search("txt", commit: true)
        try await eventuallyOnMain("the search starts") { !fixture.fakes.search.startedRequests.isEmpty }
        let hits = ["Documents/a.txt", "Documents/Folder/deep.txt"].map { path in
            SearchHit(item: FileItem(url: fixture.url(path), kind: .file), sources: [.spotlight])
        }
        fixture.fakes.search.send(.added(hits))
        try await eventuallyOnMain("the results appear") {
            tab.contents.item(withID: fixture.id("Documents/Folder/deep.txt")) != nil && tab.contents.item(withID: fixture.id("Documents/a.txt")) != nil
        }
        tab.selection.setSelection([fixture.id("Documents/a.txt"), fixture.id("Documents/Folder/deep.txt")], focus: nil)
        #expect(fixture.state(.editCopy).isEnabled)
        #expect(await fixture.perform(.editCopy) == .performed)
        #expect(Set(pastedPaths(fixture)) == [fixture.url("Documents/a.txt").commandPath, fixture.url("Documents/Folder/deep.txt").commandPath])
    }

    /// OPS-001: Copy on a navigation-pane folder node copies that folder.
    @Test func copyFromTheNavigationTreeWritesTheFolder() async throws {
        let (fixture, window, tab) = try await setup()
        let node = FileItem(url: fixture.folderURL("Documents/Folder"), kind: .folder)
        let menu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationFolder, clickedItem: node)
        #expect(fixture.app.dispatcher.state(of: .editCopy, in: menu).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.editCopy, in: menu) == .performed)
        #expect(pastedPaths(fixture) == [fixture.folderURL("Documents/Folder").commandPath])
    }

    /// OPS-001: only virtual items (Network hosts, the This Mac root) disable Copy; a mounted
    /// share copies the folder it leads to.
    @Test func copyIsDisabledForVirtualItemsOnly() async throws {
        let (fixture, window, tab) = try await setup()
        let host = VirtualItems.item(id: VirtualItems.id("host", "nas"), target: .location(.networkHost(NetworkHost(name: "nas"))), name: "nas")
        let thisMac = VirtualItems.item(id: VirtualItems.id("location", "thisMac"), target: .location(.thisMac), name: "This Mac")
        let virtualOnly = CommandContext(app: fixture.app, window: window, tab: tab, items: [host, thisMac])
        #expect(!fixture.app.dispatcher.state(of: .editCopy, in: virtualOnly).isEnabled)
        #expect(!fixture.app.dispatcher.state(of: .editCut, in: virtualOnly).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.editCopy, in: virtualOnly) == .unavailable)
        let share = VirtualItems.item(id: VirtualItems.id("share", "Projects"), target: .location(.folder(fixture.folderURL("Documents/Folder"))),
                                      name: "Projects", kind: .folder)
        let mixed = CommandContext(app: fixture.app, window: window, tab: tab, items: [host, share])
        #expect(fixture.app.dispatcher.state(of: .editCopy, in: mixed).isEnabled)
        #expect(await fixture.app.dispatcher.perform(.editCopy, in: mixed) == .performed)
        #expect(pastedPaths(fixture) == [fixture.folderURL("Documents/Folder").commandPath], "the share's folder, not the host")
    }

    @Test func cutGhostsTheItemsAndPasteMovesThem() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.editCut, in: fixture.context()) == "2 Objekte ausschneiden") }
        #expect(await fixture.perform(.editCut) == .performed)
        #expect(fixture.app.clipboard.hasPendingCut)
        let target = try await fixture.openWindow(at: "Target")
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.editPaste, in: fixture.context(target)) == "Paste 2 Items")
        }
        #expect(await fixture.app.dispatcher.perform(.editPaste, in: fixture.context(target)) == .performed)
        guard case .move(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a move, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(sources.count == 2)
        #expect(destination.commandPath == fixture.folderURL("Target").commandPath)
        _ = window
    }

    @Test func pasteIsDisabledWithoutFilesAndExplainsItselfByKey() async throws {
        let (fixture, window, _) = try await setup()
        let state = fixture.state(.editPaste)
        #expect(!state.isEnabled)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.state(.editPaste).unavailableMessage == "Nothing to paste")
        }
        pasteboard(fixture).clearContents()
        pasteboard(fixture).setString("text", forType: .string)
        #expect(!fixture.state(.editPaste).isEnabled, "text is not pasteable as files")
        #expect(await fixture.perform(.editPaste, surface: .keyboard) == .unavailable)
        #expect(fixture.fakes.sounds.sounds.contains("beep"))
        #expect(fixture.app.feedback.message(for: window.id) != nil)
    }

    @Test func pasteIntoAFolderTargetsThatFolder() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        let folder = try #require(tab.contents.item(withID: fixture.id("Documents/Folder")))
        let menu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folder, clickedItem: folder)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editPaste, in: menu) == "Paste Into Folder") }
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.editPaste, in: menu) == "In Ordner einsetzen") }
        #expect(await fixture.app.dispatcher.perform(.editPaste, in: menu) == .performed)
        guard case .copy(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(destination.commandPath == fixture.folderURL("Documents/Folder").commandPath)
    }

    @Test func pasteWithAChildRowSelectedGoesIntoTheRootFolder() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        try await fixture.select(["Documents/Folder"], in: tab)
        await fixture.perform(.editPaste)
        guard case .copy(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        #expect(destination.commandPath == fixture.folderURL("Documents").commandPath)
    }

    @Test func moveItemHereForcesAMove() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        let target = try await fixture.openWindow(at: "Target")
        LocalizationOverride.withLanguage("de") { #expect(fixture.title(.editMoveItemHere, in: fixture.context(target)) == "Objekt hierher bewegen") }
        #expect(await fixture.app.dispatcher.perform(.editMoveItemHere, in: fixture.context(target)) == .performed)
        guard case .move? = fixture.lastIntent else {
            Issue.record("expected a move")
            return
        }
    }

    @Test func pasteIsDisabledInLocationsWithoutPaste() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        try await fixture.openWindow(at: .home)
        #expect(!fixture.state(.editPaste).isEnabled)
        #expect(!fixture.state(.editPasteAlias).isEnabled)
    }

    // MARK: NAV-G023

    /// A write-only drop box (`d-wx------`) lists nothing: Select All, Cut and Copy are disabled
    /// on every surface, while Paste stays enabled and copies into it.
    @Test func aWriteOnlyFolderOffersPasteButNotSelectAllCutOrCopy() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(await fixture.perform(.editCopy) == .performed)
        fixture.folder("Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        await tab.navigate(to: fixture.location("Inbox"))
        try await fixture.waitUntilLoaded(tab)
        try await eventuallyOnMain("the access class is known") { tab.directory?.accessClass == .writeOnly }
        for surface in [CommandSurface.menuBar, .keyboard, .commandBar] {
            for command in [CommandID.selectAll, .editCut, .editCopy] {
                #expect(!fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: surface)).isEnabled, "\(command) (\(surface))")
            }
            #expect(fixture.app.dispatcher.state(of: .editPaste, in: fixture.context(window, surface: surface)).isEnabled, "Paste (\(surface))")
        }
        #expect(await fixture.perform(.editPaste) == .performed)
        guard case .copy(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a copy into the drop box, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(sources.map(\.lastPathComponent) == ["a.txt"])
        #expect(destination.commandPath == fixture.home + "/Inbox")
    }

    // MARK: OPS-002, DEV-012

    /// A read-only disk image: its items can be copied out (Copy, Copy To), but not cut, moved,
    /// renamed or deleted, and nothing can be pasted or created in its folders; the same holds
    /// for its items among search results, while other results stay cuttable.
    @Test func itemsOnAReadOnlyVolumeCanOnlyBeCopiedOut() async throws {
        let (fixture, _, documents) = try await setup()
        try await fixture.select(["Documents/b.txt"], in: documents)
        #expect(await fixture.perform(.editCopy) == .performed, "the clipboard holds a file")
        let image = FakeVolumeEvents.volume(name: "Installer", mountPoint: "/Volumes/Installer", uuid: "IMG", kind: .diskImage, isReadOnly: true)
        fixture.fileSystem.addFolder("/Volumes/Installer")
        fixture.fileSystem.addFile("/Volumes/Installer/Read Me.txt")
        fixture.fileSystem.addFolder("/Volumes/Installer/Extras")
        try await fixture.setVolumes([image])
        let window = try await fixture.openWindow(at: .folder(URL(filePath: "/Volumes/Installer", directoryHint: .isDirectory)))
        let tab = try #require(window.activeTab)
        let readMe = ItemID(url: URL(filePath: "/Volumes/Installer/Read Me.txt"))
        try await eventuallyOnMain("the image lists") { tab.contents.item(withID: readMe) != nil }
        tab.selection.setSelection([readMe], focus: readMe)
        for surface in [CommandSurface.menuBar, .commandBar, .keyboard] {
            let context = fixture.context(window, surface: surface)
            for command in [CommandID.editCut, .editMoveTo, .editMoveToFolder, .fileRename, .fileMoveToTrash, .fileDeletePermanently, .editPaste,
                            .fileNewFolder, .fileNewMenu, .fileNewTextDocument] {
                #expect(!fixture.app.dispatcher.state(of: command, in: context).isEnabled, "\(command) (\(surface))")
            }
            for command in [CommandID.editCopy, .editCopyTo, .editCopyToFolder] {
                #expect(fixture.app.dispatcher.state(of: command, in: context).isEnabled, "\(command) (\(surface)): copying out works")
            }
        }
        #expect(await fixture.perform(.editCut) == .unavailable)
        #expect(fixture.app.clipboard.cutItemIDs.isEmpty, "nothing is cut")
        let extras = try #require(tab.contents.item(withID: ItemID(url: URL(filePath: "/Volumes/Installer/Extras"))))
        let folderMenu = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .folder, clickedItem: extras)
        #expect(!fixture.app.dispatcher.state(of: .fileRename, in: folderMenu).isEnabled, "a folder on the image cannot be renamed")
        #expect(fixture.app.dispatcher.state(of: .editCopy, in: folderMenu).isEnabled)

        // Search results mix volumes: only the image's item is protected.
        let results = try #require(fixture.app.windows.first { $0.activeTab === documents })
        await documents.search.search("txt", commit: true)
        try await eventuallyOnMain("the search starts") { !fixture.fakes.search.startedRequests.isEmpty }
        fixture.fakes.search.send(.added([
            SearchHit(item: FileItem(url: URL(filePath: "/Volumes/Installer/Read Me.txt"), kind: .file), sources: [.spotlight]),
            SearchHit(item: FileItem(url: fixture.url("Documents/a.txt"), kind: .file), sources: [.spotlight]),
        ]))
        try await eventuallyOnMain("the results appear") {
            documents.contents.item(withID: readMe) != nil && documents.contents.item(withID: fixture.id("Documents/a.txt")) != nil
        }
        fixture.app.keyWindowID = results.id
        documents.selection.setSelection([readMe], focus: readMe)
        for command in [CommandID.editCut, .fileRename, .fileMoveToTrash, .editMoveTo] {
            #expect(!fixture.state(command).isEnabled, "\(command) on the image's search result")
        }
        #expect(fixture.state(.editCopy).isEnabled)
        documents.selection.setSelection([fixture.id("Documents/a.txt")], focus: fixture.id("Documents/a.txt"))
        #expect(fixture.state(.editCut).isEnabled, "a result in the home folder can be cut")
        #expect(fixture.state(.fileMoveToTrash).isEnabled)
    }

    // MARK: OPS-009, OPS-008

    @Test func pasteAliasCreatesAliasesAndKeepsTheCut() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCut)
        let target = try await fixture.openWindow(at: "Target")
        #expect(await fixture.app.dispatcher.perform(.editPasteAlias, in: fixture.context(target)) == .performed)
        guard case .createAliases(let targets, let folder, .pasteAlias)? = fixture.lastIntent else {
            Issue.record("expected Paste Alias")
            return
        }
        #expect(targets == [fixture.url("Documents/a.txt")])
        #expect(folder?.commandPath == fixture.folderURL("Target").commandPath)
        #expect(fixture.app.clipboard.hasPendingCut, "Paste Alias does not consume a cut")
    }

    @Test func pasteAsNewFileIsOfferedForTextOnly() async throws {
        let (fixture, _, _) = try await setup()
        #expect(fixture.state(.editPasteAsNewFile).isHidden)
        pasteboard(fixture).clearContents()
        pasteboard(fixture).setString("Hello", forType: .string)
        #expect(fixture.state(.editPasteAsNewFile).isEnabled)
        #expect(await fixture.perform(.editPasteAsNewFile) == .performed)
        guard case .newDocument(let folder, _, _, _)? = fixture.lastIntent else {
            Issue.record("expected a new document, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(fixture.app.operations.jobs.last?.origin.renamesResult == true)
    }

    /// OPS-008: an image on the pasteboard becomes "Pasted Image.png" / „Eingefügtes Bild.png“,
    /// selected in rename mode; a second paste gets the next free number; ⌘V stays disabled.
    @Test func pasteAsNewFileOfAnImageCreatesPastedImage() async throws {
        let (fixture, _, _) = try await setup()
        let image = NSImage(size: NSSize(width: 4, height: 4))
        image.lockFocus()
        NSColor.red.setFill()
        NSRect(x: 0, y: 0, width: 4, height: 4).fill()
        image.unlockFocus()
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        pasteboard(fixture).clearContents()
        pasteboard(fixture).setData(png, forType: .png)
        #expect(fixture.state(.editPasteAsNewFile).isEnabled)
        #expect(!fixture.state(.editPaste).isEnabled, "⌘V never creates files from images")
        #expect(await fixture.perform(.editPasteAsNewFile) == .performed)
        guard case .newDocument(let folder, let name, .data(let data), .pasteAsNewFile)? = fixture.lastIntent else {
            Issue.record("expected a new document, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(name == DragPasteboard.pastedImageName)
        #expect(data == png)
        #expect(fixture.app.operations.jobs.last?.origin.renamesResult == true, "the new file is selected in rename mode")
        #expect(fixture.app.operations.jobs.last?.origin.selectsResults == true)
        LocalizationOverride.withLanguage("en") {
            #expect(DragPasteboard.pastedImageName == "Pasted Image.png")
            #expect(Array(NewDocumentJob.candidates(for: DragPasteboard.pastedImageName, style: .windows).prefix(2)) == ["Pasted Image.png", "Pasted Image (2).png"])
        }
        LocalizationOverride.withLanguage("de") { #expect(DragPasteboard.pastedImageName == "Eingefügtes Bild.png") }
    }

    /// OPS-008: a web URL becomes an internet shortcut (OPS-103).
    @Test func pasteAsNewFileOfAWebURLCreatesAnInternetShortcut() async throws {
        let (fixture, _, _) = try await setup()
        let link = try #require(URL(string: "https://www.example.com/docs"))
        pasteboard(fixture).clearContents()
        pasteboard(fixture).writeObjects([link as NSURL])
        #expect(fixture.state(.editPasteAsNewFile).isEnabled)
        #expect(!fixture.state(.editPaste).isEnabled)
        #expect(await fixture.perform(.editPasteAsNewFile) == .performed)
        guard case .createInternetShortcut(let url, _, let folder)? = fixture.lastIntent else {
            Issue.record("expected an internet shortcut, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(url == link)
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
    }

    /// OPS-008: hidden while the pasteboard holds file URLs.
    @Test func pasteAsNewFileIsHiddenForFiles() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        #expect(fixture.state(.editPasteAsNewFile).isHidden)
    }

    /// CMD-000: Paste has the same enablement in the menu bar, the command bar, the folder
    /// context menu and the See more menu for no files, files in a writable folder and files in
    /// the Trash.
    @Test func pasteAgreesOnEverySurface() async throws {
        let (fixture, window, tab) = try await setup()
        func states(_ window: WindowModel, background: ContextMenuLayout.TargetKind) -> [Bool] {
            let tab = window.activeTab
            let contexts = [
                fixture.context(window, surface: .menuBar),
                fixture.context(window, surface: .commandBar),
                fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: background),
                // The See more menu validates in the command bar's context.
                fixture.app.dispatcher.context(for: window, surface: .commandBar),
            ]
            return contexts.map { fixture.app.dispatcher.state(of: .editPaste, in: $0).isEnabled }
        }
        pasteboard(fixture).clearContents()
        #expect(states(window, background: .folderBackground) == [false, false, false, false], "(a) no files on the pasteboard")
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.editCopy)
        tab.selection.setSelection([], focus: nil)
        #expect(states(window, background: .folderBackground) == [true, true, true, true], "(b) files in a writable folder")
        let trash = try await fixture.openWindow(at: .trash)
        #expect(states(trash, background: .trashBackground) == [false, false, false, false], "(c) files in the Trash")
    }

    @Test func pasteAndMatchStyleBelongsToTextFields() async throws {
        let (fixture, window, _) = try await setup()
        #expect(!fixture.state(.editPasteAndMatchStyle).isEnabled)
        let field = fixture.app.dispatcher.context(for: window, surface: .keyboard, focus: .addressField)
        #expect(fixture.app.dispatcher.state(of: .editPasteAndMatchStyle, in: field).isEnabled)
    }

    // MARK: OPS-014, NAV-018, NAV-G003

    @Test func copyAsPathQuotesEachPathOnItsOwnLine() async throws {
        let (fixture, _, tab) = try await setup()
        await fixture.perform(.editCopyAsPath)
        #expect(pasteboard(fixture).string(forType: .string) == "\"" + fixture.home + "/Documents\"", "without a selection: the current folder")
        try await fixture.select(["Documents/My File.txt", "Documents/a.txt"], in: tab)
        await fixture.perform(.editCopyAsPath)
        #expect(pasteboard(fixture).string(forType: .string) == "\"\(fixture.home)/Documents/a.txt\"\n\"\(fixture.home)/Documents/My File.txt\"")
        #expect(!(pasteboard(fixture).types ?? []).contains(.fileURL), "only text on the pasteboard")
        await fixture.perform(.editCopyAsPathUnquoted)
        #expect(pasteboard(fixture).string(forType: .string) == "\(fixture.home)/Documents/a.txt\n\(fixture.home)/Documents/My File.txt")
        try await fixture.set(AppSettings.CopyAsPathFormat.shellEscaped, for: AppSettings.Keys.filesCopyAsPathFormat)
        try await fixture.select(["Documents/My File.txt"], in: tab)
        await fixture.perform(.editCopyAsPath)
        // OPS-014: the POSIX single-quoted form.
        #expect(pasteboard(fixture).string(forType: .string) == "'" + fixture.home + "/Documents/My File.txt'")
    }

    /// OPS-014: `shellEscaped` writes `'it'\''s'` for a quote and one quoted path per line.
    @Test func shellEscapedPathsUseSingleQuotes() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["it's.txt", "My File.txt"], in: "Quotes")
        let window = try await fixture.openWindow(at: "Quotes")
        try await fixture.set(AppSettings.CopyAsPathFormat.shellEscaped, for: AppSettings.Keys.filesCopyAsPathFormat)
        try await fixture.select(["Quotes/it's.txt", "Quotes/My File.txt"], in: window.activeTab)
        await fixture.perform(.editCopyAsPath)
        let text = try #require(pasteboard(fixture).string(forType: .string))
        #expect(Set(text.split(separator: "\n").map(String.init))
            == ["'\(fixture.home)/Quotes/it'\\''s.txt'", "'\(fixture.home)/Quotes/My File.txt'"])
    }

    @Test func copyPathVariants() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.b.txt"], in: tab)
        await fixture.perform(.editCopyName)
        #expect(pasteboard(fixture).string(forType: .string) == "a.b.txt")
        await fixture.perform(.editCopyNameWithoutExtension)
        #expect(pasteboard(fixture).string(forType: .string) == "a.b")
        await fixture.perform(.editCopyParentPath)
        #expect(pasteboard(fixture).string(forType: .string) == fixture.home + "/Documents")
        await fixture.perform(.editCopyHomeRelativePath)
        #expect(pasteboard(fixture).string(forType: .string) == "~/Documents/a.b.txt")
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        await fixture.perform(.editCopyName)
        #expect(pasteboard(fixture).string(forType: .string) == "a.txt\nb.txt")
        await fixture.perform(.editCopyParentPath)
        #expect(pasteboard(fixture).string(forType: .string) == fixture.home + "/Documents", "one line per parent folder")
    }

    @Test func copyAsUNCPathNeedsASharedVolume() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(!fixture.state(.editCopyAsUNCPath).isEnabled)
    }

    // MARK: Undo (OPS-106 … OPS-108)

    @Test func undoAndRedoFollowTheHistory() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.editUndo).isEnabled)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editUndo, in: fixture.context()) == "Undo") }
        let record = UndoRecord(kind: .rename, items: [], date: Date(timeIntervalSinceReferenceDate: 800_000_000))
        fixture.app.undo.register(record, origin: .none)
        #expect(fixture.state(.editUndo).isEnabled)
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.editUndo, in: fixture.context()).hasPrefix("Undo ")) }
        fixture.fakes.runner.setAutoOutcome { _ in OperationOutcome() }
        #expect(await fixture.perform(.editUndo) == .performed)
        #expect(fixture.fakes.undo.builtJobs.count == 1)
        #expect(!fixture.state(.editUndo).isEnabled)
        #expect(await fixture.perform(.editUndo, surface: .keyboard) == .unavailable)
    }
}
