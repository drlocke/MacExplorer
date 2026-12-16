import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// New items, rename, duplicate, aliases, delete, Properties, Batch Rename and Print
/// (OPS-021, OPS-075 … OPS-102, OPS-094, PANE-106, CMD-196, DEV-147, SRCH-027).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct FileCommandHandlerTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt", "c.txt"], in: "Documents")
        fixture.folder("Documents/Folder")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: MENUS-G9

    /// ⌘⌫, ⌦ and ⇧⌦ pressed while the address, search or rename field edits change only the
    /// text (forwarded to the field editor); F2 starts no rename. Nothing is trashed or deleted.
    @Test func deleteKeysAndF2InATextFieldEditOnlyTheText() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        var forwarded = 0
        fixture.environment.forwardDeleteKeyToFieldEditor = {
            forwarded += 1
            return true
        }
        for focus in [KeyShortcut.Scope.addressField, .searchField, .renameField] {
            let key = fixture.app.dispatcher.context(for: window, surface: .keyboard, focus: focus)
            #expect(await fixture.app.dispatcher.perform(.fileMoveToTrash, in: key) == .performed, "\(focus)")
            #expect(await fixture.app.dispatcher.perform(.fileDeletePermanently, in: key) == .performed, "\(focus)")
            #expect(await fixture.app.dispatcher.perform(.fileRename, in: key) == .performed, "\(focus)")
        }
        #expect(forwarded == 6)
        #expect(fixture.jobs.deleteRequests.isEmpty, "no item went to the Trash or was deleted")
        #expect(!tab.rename.isEditing, "F2 started no rename")
    }

    /// The menu bar's key equivalents behave the same while a field edits; a menu opened with the
    /// pointer validates normally.
    @Test func menuKeyEquivalentsFollowTheEditingField() async throws {
        let (fixture, window, tab) = try await setup()
        var forwarded = 0
        fixture.environment.forwardDeleteKeyToFieldEditor = {
            forwarded += 1
            return true
        }
        fixture.environment.isHandlingKeyEvent = { true }
        let menu = fixture.app.dispatcher.context(for: window, surface: .menuBar, focus: .addressField)
        #expect(fixture.app.dispatcher.state(of: .fileMoveToTrash, in: menu).isEnabled, "⌘⌫ must reach the field even without a selection")
        #expect(await fixture.app.dispatcher.perform(.fileMoveToTrash, in: menu) == .performed)
        #expect(forwarded == 1)
        fixture.environment.isHandlingKeyEvent = { false }
        #expect(!fixture.app.dispatcher.state(of: .fileMoveToTrash, in: menu).isEnabled, "a pointer-opened menu validates the selection")
        try await fixture.select(["Documents/a.txt"], in: tab)
        let pointer = fixture.app.dispatcher.context(for: window, surface: .menuBar, focus: .addressField)
        #expect(await fixture.app.dispatcher.perform(.fileMoveToTrash, in: pointer) == .performed)
        #expect(fixture.jobs.deleteRequests.count == 1, "choosing the menu item with the pointer trashes the selection")
        #expect(forwarded == 1)
    }

    @Test func keysInTheItemListStillActOnItems() async throws {
        let (fixture, window, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        let list = fixture.app.dispatcher.context(for: window, surface: .keyboard, focus: .itemList)
        #expect(await fixture.app.dispatcher.perform(.fileMoveToTrash, in: list) == .performed)
        #expect(fixture.jobs.deleteRequests.count == 1)
    }

    // MARK: OPS-095, OPS-100, OPS-096

    @Test func newFolderIsCreatedInTheCurrentFolderAndRenamed() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Folder"], in: tab)
        #expect(fixture.state(.fileNewFolder).isEnabled)
        #expect(await fixture.perform(.fileNewFolder) == .performed)
        guard case .newFolder(let folder, let name)? = fixture.lastIntent else {
            Issue.record("expected a new folder, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath, "VIEWS-G235: the tab's root, not the selected folder")
        #expect(name == nil)
        #expect(fixture.app.operations.jobs.last?.origin.renamesResult == true)
        #expect(fixture.app.operations.jobs.last?.origin.tabID == tab.id)
    }

    @Test func newFolderOnAFolderNodeGoesInsideTheNode() async throws {
        let (fixture, window, tab) = try await setup()
        let node = try #require(tab.contents.item(withID: fixture.id("Documents/Folder")))
        let context = fixture.app.dispatcher.contextMenuContext(tab: tab, window: window, targetKind: .navigationFolder, clickedItem: node)
        #expect(await fixture.app.dispatcher.perform(.fileNewFolder, in: context) == .performed)
        guard case .newFolder(let folder, _)? = fixture.lastIntent else {
            Issue.record("expected a new folder")
            return
        }
        #expect(folder.commandPath == fixture.folderURL("Documents/Folder").commandPath)
    }

    @Test func newItemsAreDisabledWhereNothingCanBeCreated() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: .home)
        for command in [CommandID.fileNewFolder, .fileNewMenu, .fileNewTextDocument, .fileNewFolderWithSelection, .fileNewAlias] {
            #expect(!fixture.state(command).isEnabled, "\(command) on Home")
        }
    }

    /// CMD-001: New ▸ and New Folder are disabled in This Mac and Network (nothing can be
    /// created there), while a folder of the same window enables them again.
    @Test func newIsDisabledInThisMacAndNetwork() async throws {
        let fixture = try await CommandFixture.make()
        for location in [Location.thisMac, .network] {
            // Network keeps browsing, so the window is not waited for until "loaded": the
            // capabilities come from the location's provider at once.
            let window = await fixture.app.openWindow(at: location)
            fixture.attach(window)
            fixture.app.keyWindowID = window.id
            try await eventuallyOnMain("\(location) opens") { window.activeTab?.location == location && window.activeTab?.isNavigating == false }
            for command in [CommandID.fileNewMenu, .fileNewFolder, .fileNewTextDocument] {
                for surface in [CommandSurface.menuBar, .commandBar, .keyboard] {
                    #expect(!fixture.app.dispatcher.state(of: command, in: fixture.context(window, surface: surface)).isEnabled,
                            "\(command) in \(location) (\(surface))")
                }
            }
            #expect(await fixture.app.dispatcher.perform(.fileNewFolder, in: fixture.context(window)) == .unavailable)
            await window.activeTab?.navigate(to: fixture.location("Documents"))
            try await fixture.waitUntilLoaded(window.activeTab)
            #expect(fixture.app.dispatcher.state(of: .fileNewMenu, in: fixture.context(window)).isEnabled, "a folder accepts new items")
        }
        #expect(fixture.jobs.intents.isEmpty, "nothing was created")
    }

    @Test func newFolderIsDisabledInSearchResults() async throws {
        let (fixture, _, tab) = try await setup()
        await tab.search.search("a", commit: true)
        #expect(!fixture.state(.fileNewFolder).isEnabled)
        #expect(!fixture.state(.fileNewTextDocument).isEnabled)
    }

    @Test func newFolderWithSelectionMovesTheItemsAndCountsThem() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/c.txt"], in: tab)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileNewFolderWithSelection, in: fixture.context()) == "New Folder with Selection (3 Items)")
        }
        #expect(await fixture.perform(.fileNewFolderWithSelection) == .performed)
        guard case .newFolderWithSelection(let items, let folder)? = fixture.lastIntent else {
            Issue.record("expected New Folder with Selection")
            return
        }
        #expect(items.count == 3)
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(fixture.app.operations.jobs.last?.origin.renamesResult == true)
    }

    @Test func builtInDocumentsUseTheirTemplates() async throws {
        let (fixture, _, _) = try await setup()
        let expected: [(CommandID, NewItemTemplate.BuiltIn)] = [
            (.fileNewTextDocument, .textDocument), (.fileNewRichTextDocument, .richTextDocument), (.fileNewBitmapImage, .bitmapImage),
            (.fileNewCompressedFolder, .compressedFolder),
        ]
        for (command, type) in expected {
            #expect(await fixture.perform(command) == .performed)
            guard case .newItem(let template, let folder)? = fixture.lastIntent else {
                Issue.record("expected a new item for \(command)")
                continue
            }
            #expect(template.source == .builtIn(type))
            #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        }
    }

    @Test func newFromTemplateByPayloadAndThroughTheSheet() async throws {
        let (fixture, _, _) = try await setup()
        let invoice = try #require(fixture.templates.list.last)
        #expect(await fixture.perform(.fileNewFromTemplate, payload: .string(invoice.id)) == .performed)
        guard case .newItem(let template, _)? = fixture.lastIntent else {
            Issue.record("expected a template item")
            return
        }
        #expect(template.id == invoice.id)

        fixture.dialogs.newFromTemplateResult = NewFromTemplateResult(template: invoice, name: "Offer.docx")
        #expect(await fixture.perform(.fileNewFromTemplate) == .performed)
        #expect(fixture.dialogs.callNames.last == "newFromTemplate")
        guard case .newItem(let named, _)? = fixture.lastIntent else {
            Issue.record("expected a named template item")
            return
        }
        #expect(named.defaultName == "Offer.docx")
        fixture.dialogs.newFromTemplateResult = nil
        #expect(await fixture.perform(.fileNewFromTemplate) == .cancelled)
        #expect(await fixture.perform(.fileNewFromTemplate, payload: .string("missing")) == .unavailable)
    }

    @Test func openTemplatesFolderCreatesAndShowsIt() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.fileSystem.addFolder(fixture.root + "/Templates")
        #expect(await fixture.perform(.fileOpenTemplatesFolder) == .performed)
        #expect(fixture.templates.ensuredFolder)
        #expect(tab.location.folderURL?.commandPath == fixture.root + "/Templates")
    }

    @Test func symbolicLinkAsksForTheOriginal() async throws {
        let (fixture, _, _) = try await setup()
        fixture.dialogs.chosenFolder = fixture.url("Documents/a.txt")
        #expect(await fixture.perform(.fileNewSymbolicLink) == .performed)
        guard case .chooseFolder(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the picker")
            return
        }
        #expect(request.allowsFiles)
        #expect(request.initialFolder?.commandPath == fixture.folderURL("Documents").commandPath)
        guard case .createSymbolicLink(let target, let folder, let name)? = fixture.lastIntent else {
            Issue.record("expected a symbolic link")
            return
        }
        #expect(target == fixture.url("Documents/a.txt"))
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(name == nil)
        fixture.dialogs.chosenFolder = nil
        #expect(await fixture.perform(.fileNewSymbolicLink) == .cancelled)
    }

    // MARK: OPS-102

    /// The New Alias wizard's answer of the dialog presenter (`DialogPresenting.newAlias`).
    private func answer(_ fixture: CommandFixture, _ target: NewAliasResult.Target, name: String) {
        fixture.dialogs.newAliasResult = NewAliasResult(target: target, name: name)
    }

    /// Alias… runs the dialog presenter's New Alias wizard in the open folder instead of the
    /// picker; a cancelled wizard creates nothing, and Symbolic Link… does not run it.
    @Test func newAliasRunsTheWizardInTheOpenFolder() async throws {
        let (fixture, _, _) = try await setup()
        fixture.dialogs.newAliasResult = nil
        #expect(await fixture.perform(.fileNewAlias) == .cancelled)
        let requests = fixture.dialogs.calls.compactMap { call -> NewAliasRequest? in
            if case .newAlias(let request) = call { return request }
            return nil
        }
        #expect(requests.map(\.folder.commandPath) == [fixture.folderURL("Documents").commandPath])
        #expect(!fixture.dialogs.callNames.contains("chooseFolder"), "the wizard replaces the picker")
        #expect(fixture.jobs.intents.isEmpty)

        fixture.dialogs.chosenFolder = fixture.url("Documents/a.txt")
        #expect(await fixture.perform(.fileNewSymbolicLink) == .performed)
        #expect(fixture.dialogs.callNames.filter { $0 == "newAlias" }.count == 1, "Symbolic Link… does not run the wizard")
        guard case .createSymbolicLink? = fixture.lastIntent else {
            Issue.record("expected a symbolic link, got \(String(describing: fixture.lastIntent))")
            return
        }
    }

    /// A host that shows its own wizard through the command panels answers instead of the
    /// dialog presenter; its answer creates the same items.
    @Test func aHostsOwnWizardAnswersFirst() async throws {
        let (fixture, _, _) = try await setup()
        fixture.panels.aliasWizardChoice = .cancelled
        #expect(await fixture.perform(.fileNewAlias) == .cancelled)
        #expect(fixture.panels.aliasWizardFolders.map(\.commandPath) == [fixture.folderURL("Documents").commandPath])
        #expect(!fixture.dialogs.callNames.contains("newAlias"), "the presenter's wizard is not shown as well")

        let report = try fixture.temp.createFile("root/Users/alex/Documents/Report.pdf", contents: "pdf")
        fixture.panels.aliasWizardChoice = .create(.item(report), name: "Quarterly Report")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createNamedAlias(let target, _, let name)? = fixture.lastIntent else {
            Issue.record("expected a named alias, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(target == report && name == "Quarterly Report")
        #expect(NewAliasTarget.locationFile(report).wizardTarget == .locationFile(report))
        #expect(NewAliasTarget.internetShortcut(report).wizardTarget == .internetShortcut(report))
    }

    /// Finish with an address: `https` and `mailto` give an internet shortcut named as typed
    /// (`.webloc` on APFS), a server address a location file with the address under `URL`, its
    /// extension by scheme (`.inetloc` for `smb`, `.afploc` for `afp`); a typed extension is
    /// not doubled. Each is one job built from the Model's intents (OPS-102).
    @Test func theWizardCreatesInternetShortcutsAndLocationFiles() async throws {
        let (fixture, _, _) = try await setup()
        let documents = fixture.folderURL("Documents")
        let web = try #require(URL(string: "https://example.com/start"))
        answer(fixture, .internetShortcut(web), name: "Example Start.webloc")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createNamedInternetShortcut(let link, _, let folder, let name)? = fixture.lastIntent else {
            Issue.record("expected a named internet shortcut, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(link == web)
        #expect(name == "Example Start", "the shortcut's own extension is not doubled")
        #expect(folder.commandPath == documents.commandPath)
        let created = try await runLastIntent(fixture).createdItems
        #expect(created.map(\.lastPathComponent) == ["Example Start.webloc"])
        let webloc = try #require(created.first)
        let page = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: webloc), format: nil) as? [String: String])
        #expect(page == ["URL": "https://example.com/start"])

        let mail = try #require(URL(string: "mailto:alex@example.com"))
        answer(fixture, .internetShortcut(mail), name: "alex@example.com")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createNamedInternetShortcut(let mailLink, _, _, let mailName)? = fixture.lastIntent else {
            Issue.record("expected a named internet shortcut, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(mailLink == mail && mailName == "alex@example.com")

        let server = try #require(URL(string: "smb://nas.local/Media"))
        answer(fixture, .locationFile(server), name: "Media on NAS")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createLocationFile(let address, let locationFolder, let locationName)? = fixture.lastIntent else {
            Issue.record("expected a location file, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(address == server && locationName == "Media on NAS")
        #expect(locationFolder.commandPath == documents.commandPath)
        let file = try #require(try await runLastIntent(fixture).createdItems.first)
        #expect(file.lastPathComponent == "Media on NAS.inetloc")
        let plist = try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: file), format: nil) as? [String: String])
        #expect(plist == ["URL": "smb://nas.local/Media"])

        let afp = try #require(URL(string: "afp://files.example.com/Share"))
        answer(fixture, .locationFile(afp), name: "Share.inetloc")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createLocationFile(_, _, let shareName)? = fixture.lastIntent else {
            Issue.record("expected a location file, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(shareName == "Share")
        #expect(try await runLastIntent(fixture).createdItems.map(\.lastPathComponent) == ["Share.afploc"])
        #expect(fixture.jobs.intents.count == 4, "one job per shortcut")
        #expect(FileCommands.baseName(of: "nas.inetloc", dropping: FileCommands.locationFileExtensions) == "nas")
        #expect(FileCommands.baseName(of: "example.com", dropping: ["webloc", "url"]) == "example.com", "a host keeps its dots")
    }

    /// The job the production factory (`LiveJobFactory`) builds for the last intent, run outside
    /// the engine.
    private func runLastIntent(_ fixture: CommandFixture) async throws -> OperationOutcome {
        let intent = try #require(fixture.lastIntent)
        let runner = RecordingCommandRunner()
        let factory = LiveJobFactory(services: fixture.operationServices, archiveReader: ArchiveReader(processRunner: runner), processRunner: runner)
        return try await factory.makeJob(for: intent, settings: fixture.app.settings).run(in: RecordingOperationContext())
    }

    /// Finish with an item: one undoable Create Alias job with the typed name (the Model's
    /// `createNamedAlias` intent, OPS-102), numbered when taken (the original's own name
    /// included); the original stays untouched.
    @Test func theWizardCreatesAnAliasWithTheTypedName() async throws {
        let (fixture, _, _) = try await setup()
        let report = try fixture.temp.createFile("root/Users/alex/Documents/Report.pdf", contents: "pdf")
        answer(fixture, .item(report), name: "Quarterly Report")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createNamedAlias(let target, let folder, let name)? = fixture.lastIntent else {
            Issue.record("expected a named alias, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(target == report)
        #expect(name == "Quarterly Report")
        #expect(folder.commandPath == fixture.folderURL("Documents").commandPath)
        #expect(fixture.jobs.intents.count == 1, "one job, one undo step")

        let outcome = try await runLastIntent(fixture)
        let alias = fixture.url("Documents/Quarterly Report")
        #expect(outcome.createdItems.map(\.commandPath) == [alias.commandPath])
        #expect(try alias.resourceValues(forKeys: [.isAliasFileKey]).isAliasFile == true)
        #expect(!FileManager.default.fileExists(atPath: fixture.home + "/Documents/Report.pdf - Alias"), "no alias keeps the default name")
        let undo = try #require(outcome.undo)
        #expect(undo.action == .createAlias)
        #expect(undo.items.map(\.after.state?.path).map { $0.map { URL(filePath: $0).standardizedFileURL.path } } == [alias.standardizedFileURL.path])

        // The same name again, and the original's own name, are numbered.
        #expect(try await runLastIntent(fixture).createdItems.map(\.lastPathComponent) == ["Quarterly Report (2)"])
        answer(fixture, .item(report), name: "Report.pdf")
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        #expect(try await runLastIntent(fixture).createdItems.map(\.lastPathComponent) == ["Report (2).pdf"])
        #expect(FileManager.default.contents(atPath: report.path) == Data("pdf".utf8), "the original is untouched")
    }

    /// A drop box (write-only folder) asks before the wizard's item goes into it (NAV-G022);
    /// declining creates nothing.
    @Test func theWizardAsksBeforeWritingIntoADropBox() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.folder("Inbox")
        fixture.fileSystem.setAccessClass(.writeOnly, for: fixture.home + "/Inbox")
        await tab.navigate(to: fixture.location("Inbox"))
        try await fixture.waitUntilLoaded(tab)
        let web = try #require(URL(string: "https://example.com"))
        answer(fixture, .internetShortcut(web), name: "Example")
        fixture.dialogs.dropBoxConfirmed = false
        #expect(await fixture.perform(.fileNewAlias) == .cancelled)
        #expect(fixture.dialogs.callNames.contains("confirmDropBox"))
        #expect(fixture.jobs.intents.isEmpty)
        fixture.dialogs.dropBoxConfirmed = true
        #expect(await fixture.perform(.fileNewAlias) == .performed)
        guard case .createNamedInternetShortcut(_, _, let folder, _)? = fixture.lastIntent else {
            Issue.record("expected a named internet shortcut, got \(String(describing: fixture.lastIntent))")
            return
        }
        #expect(folder.commandPath == fixture.home + "/Inbox")
    }

    // MARK: Rename (OPS-083 … OPS-091)

    @Test func renameStartsTheInlineEditorAndCountsSeveralItems() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.fileRename).isEnabled)
        try await fixture.select(["Documents/b.txt"], in: tab)
        #expect(fixture.state(.fileRename).isEnabled)
        #expect(await fixture.perform(.fileRename) == .performed)
        #expect(tab.rename.session?.itemID == fixture.id("Documents/b.txt"))
        #expect(fixture.browser(tab)?.renamedItem == fixture.id("Documents/b.txt"))
        tab.rename.cancel()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileRename, in: fixture.context()) == "Rename 2 Items")
        }
    }

    @Test func volumesOfferRenameVolume() async throws {
        let (fixture, window, tab) = try await setup()
        let volume = FileItem(url: URL(filePath: "/Volumes/Stick", directoryHint: .isDirectory), kind: .volume)
        let context = CommandContext(app: fixture.app, window: window, tab: tab, items: [volume])
        let state = fixture.app.dispatcher.state(of: .fileRename, in: context)
        #expect(state.title == .selection(.variant(.renameVolume)))
    }

    @Test func batchRenameRunsTheSheetsRenamesAsOneStep() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        let renames = [BatchRenameEntry(url: fixture.url("Documents/a.txt"), newName: "x.txt"),
                       BatchRenameEntry(url: fixture.url("Documents/b.txt"), newName: "y.txt")]
        fixture.dialogs.bulkRenameResult = BulkRenameResult(renames: renames, rules: [.object(["kind": .string("replaceText")])])
        #expect(await fixture.perform(.fileBatchRename) == .performed)
        guard case .batchRename(let entries)? = fixture.lastIntent else {
            Issue.record("expected a batch rename")
            return
        }
        #expect(entries == renames)
        try await fixture.waitForSetting(AppSettings.Keys.uiBatchRenameLastRules, [.object(["kind": .string("replaceText")])])
        fixture.dialogs.bulkRenameResult = nil
        #expect(await fixture.perform(.fileBatchRename) == .cancelled)
    }

    // MARK: OPS-021, OPS-101

    @Test func duplicateAndCreateAliasActOnTheSelection() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.fileDuplicate).isEnabled)
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/c.txt"], in: tab)
        #expect(await fixture.perform(.fileDuplicate) == .performed)
        guard case .duplicate(let items)? = fixture.lastIntent else {
            Issue.record("expected a duplicate")
            return
        }
        #expect(items.count == 3)
        #expect(fixture.app.operations.jobs.last?.origin.selectsResults == true)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileCreateAlias, in: fixture.context()) == "Create 3 Aliases")
        }
        #expect(await fixture.perform(.fileCreateAlias) == .performed)
        guard case .createAliases(let targets, let folder, .createAlias)? = fixture.lastIntent else {
            Issue.record("expected aliases")
            return
        }
        #expect(targets.count == 3)
        #expect(folder == nil, "aliases go next to their originals")
    }

    // MARK: OPS-075, OPS-076, OPS-077

    @Test func moveToTrashAndDeletePermanentlyPlanTheirConfirmation() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        LocalizationOverride.withLanguage("en") {
            #expect(fixture.title(.fileMoveToTrash, in: fixture.context()) == "Move 2 Items to Trash")
        }
        #expect(await fixture.perform(.fileMoveToTrash) == .performed)
        #expect(fixture.jobs.deleteRequests.last?.permanently == false)
        #expect(fixture.jobs.deleteRequests.last?.items.count == 2)
        #expect(await fixture.perform(.fileDeletePermanently) == .performed)
        #expect(fixture.jobs.deleteRequests.last?.permanently == true)
        #expect(fixture.dialogs.callNames.contains("confirmDelete"), "permanent delete always confirms")
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        #expect(await fixture.perform(.fileDeletePermanently) == .cancelled)
    }

    @Test func showDeleteConfirmationTogglesTheTrashConfirmation() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(!fixture.state(.trashShowDeleteConfirmation).isChecked, "files.confirmTrash is off by default (Windows 11)")
        await fixture.perform(.trashShowDeleteConfirmation)
        try await fixture.waitForSetting(AppSettings.Keys.filesConfirmTrash, true)
        #expect(fixture.state(.trashShowDeleteConfirmation).isChecked)
        try await fixture.select(["Documents/a.txt"], in: tab)
        fixture.jobs.setDeleteConfirmation(DeleteConfirmation(kind: .moveToTrash, names: ["a.txt"]))
        fixture.dialogs.deleteResponse = DeleteConfirmationResponse(confirmed: false)
        #expect(await fixture.perform(.fileMoveToTrash) == .cancelled, "Cancel keeps the item")
    }

    @Test func trashCommandsNeedItems() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.fileMoveToTrash).isEnabled)
        #expect(!fixture.state(.fileDeletePermanently).isEnabled)
    }

    // MARK: PANE-106

    @Test func propertiesShowTheSelectionElseTheCurrentFolder() async throws {
        let (fixture, _, tab) = try await setup()
        #expect(await fixture.perform(.fileProperties) == .performed)
        guard case .showProperties(let folderRequest)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(folderRequest.items.map(\.commandPath) == [fixture.folderURL("Documents").commandPath])
        try await fixture.select(["Documents/a.txt"], in: tab)
        await fixture.perform(.fileProperties)
        guard case .showProperties(let itemRequest)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(itemRequest.items == [fixture.url("Documents/a.txt")])
    }

    @Test func propertiesOfVirtualLocations() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: .thisMac)
        await fixture.perform(.fileProperties)
        guard case .showProperties(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected Properties")
            return
        }
        #expect(request.location == .thisMac)
        let trash = try await fixture.openWindow(at: .trash)
        await fixture.app.dispatcher.perform(.fileProperties, in: fixture.context(trash))
        guard case .showSettings(let tab)? = fixture.dialogs.calls.last else {
            Issue.record("the Trash opens Settings ▸ Files")
            return
        }
        #expect(tab == .files)
    }

    // MARK: DEV-147, CMD-196

    @Test func printSendsTheDocumentsAndAsksAboveTheLimit() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/a.txt"], in: tab)
        #expect(await fixture.perform(.filePrint) == .performed)
        #expect(fixture.printer.printed == [[fixture.url("Documents/a.txt")]])
        try await fixture.set(2, for: AppSettings.Keys.filesConfirmOpeningMoreThan)
        try await fixture.select(["Documents/a.txt", "Documents/b.txt", "Documents/c.txt"], in: tab)
        fixture.dialogs.openManyConfirmed = false
        #expect(await fixture.perform(.filePrint) == .cancelled)
        #expect(fixture.printer.printed.count == 1)
        #expect(fixture.dialogs.openManyVerbs.last == .print, "D-68: the Print variant of the question")
        fixture.dialogs.openManyConfirmed = true
        #expect(await fixture.perform(.filePrint) == .performed)
        #expect(fixture.printer.printed.last?.count == 3)
    }

    @Test func printIsDisabledForFolders() async throws {
        let (fixture, _, tab) = try await setup()
        try await fixture.select(["Documents/Folder"], in: tab)
        #expect(!fixture.state(.filePrint).isEnabled)
    }

    // MARK: SRCH-027

    @Test func searchResultsAllowItemCommandsButNoNewItems() async throws {
        let (fixture, _, tab) = try await setup()
        await tab.search.search("a", commit: true)
        let hit = FileItem(url: fixture.url("Documents/a.txt"), kind: .file)
        let context = CommandContext(app: fixture.app, tab: tab, items: [hit])
        let dispatcher = fixture.app.dispatcher
        #expect(dispatcher.state(of: .fileRename, in: context).isEnabled)
        #expect(dispatcher.state(of: .fileMoveToTrash, in: context).isEnabled)
        #expect(dispatcher.state(of: .fileProperties, in: context).isEnabled)
        #expect(dispatcher.state(of: .editCut, in: context).isEnabled)
        #expect(!dispatcher.state(of: .fileNewFolder, in: context).isEnabled)
        #expect(!dispatcher.state(of: .editPaste, in: context).isEnabled)
    }
}
