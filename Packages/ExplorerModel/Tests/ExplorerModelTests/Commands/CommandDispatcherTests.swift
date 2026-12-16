import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

@MainActor
@Suite struct CommandRegistryTests {
    @Test func handlersAreFoundThroughAliasesAndLaterRegistrationsWin() {
        let registry = CommandRegistry()
        let first = BlockCommandHandler([.searchCopySearchLink, .viewRefresh]) { _, _ in .performed }
        registry.register(first)
        #expect(first.commandIDs == [.searchCopyLink, .viewRefresh], "aliases are canonicalized")
        #expect(registry.handler(for: .searchCopySearchLink) === first)
        #expect(registry.isHandled(.searchCopyLink))
        let second = BlockCommandHandler([.viewRefresh]) { _, _ in .cancelled }
        registry.register(second)
        #expect(registry.handler(for: .viewRefresh) === second)
        #expect(registry.handledCommands == [.searchCopyLink, .viewRefresh])
        #expect(registry.unhandledCatalogCommands.contains(.editCopy))
        #expect(!registry.unhandledCatalogCommands.contains(.viewRefresh))
        #expect(!registry.unhandledCatalogCommands.contains(.imageEraseObjects), "commands that are not provided need no handler")
        registry.unregister([.viewRefresh])
        #expect(!registry.isHandled(.viewRefresh))
    }

    @Test func stateHelpers() {
        #expect(CommandState.enabled.isEnabled)
        #expect(!CommandState.disabled.isEnabled)
        #expect(CommandState.hidden.isHidden)
        #expect(CommandState.toggle(true).isChecked)
        #expect(!CommandState.toggle(false, isEnabled: false).isEnabled)
        LocalizationOverride.withLanguage("en") {
            #expect(CommandTitle.text("Undo Rename").text(for: .editUndo) == "Undo Rename")
            #expect(CommandTitle.selection(.standard).text(for: .editCopy) == "Copy")
            #expect(CommandTitle.selection(.count(3)).text(for: .editCopy) == "Copy 3 Items")
        }
    }

    @Test func surfacesAndModifiers() {
        #expect(CommandSurface.keyboard.isKeyboard)
        #expect(!CommandSurface.menuBar.isKeyboard)
        let modifiers = CommandModifiers([.option, .shift] as NSEvent.ModifierFlags)
        #expect(modifiers == [.option, .shift])
        #expect(CommandModifiers([.command, .control] as NSEvent.ModifierFlags) == [.command, .control])
    }
}

@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct CommandDispatcherTests {
    private func setup() async throws -> (ModelFixture, WindowModel, TabModel) {
        let fixture = try await ModelFixture.make()
        fixture.files(["a.png", "b.png", "Archive.zip", "Disk.dmg"], in: "Documents")
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Folder")
        let window = try await fixture.openWindow(at: "Documents")
        fixture.app.keyWindowID = window.id
        return (fixture, window, try #require(window.activeTab))
    }

    // MARK: Validation (plan §4.5)

    @Test func unprovidedCommandsAreHiddenAndUnhandledOnesDisabled() async throws {
        let (fixture, window, _) = try await setup()
        let dispatcher = fixture.app.dispatcher
        let context = dispatcher.context(for: window, surface: .menuBar)
        #expect(dispatcher.state(of: .imageEraseObjects, in: context) == .hidden)
        #expect(dispatcher.state(of: .viewRefresh, in: context) == .disabled)
        fixture.app.commands.register(BlockCommandHandler([.viewRefresh], state: { _, _ in .toggle(true) }) { _, _ in .performed })
        #expect(dispatcher.state(of: .viewRefresh, in: context).isChecked)
        #expect(dispatcher.isEnabled(.viewRefresh, in: context))
        #expect(await dispatcher.perform(.editCopy, in: context) == .unhandled)
    }

    @Test func performingRunsTheHandlerOrItsAlternate() async throws {
        let (fixture, window, tab) = try await setup()
        let dispatcher = fixture.app.dispatcher
        var performed: [CommandID] = []
        var reported: [(CommandID, CommandResult)] = []
        dispatcher.onPerform = { reported.append(($0, $1)) }
        fixture.app.commands.register(BlockCommandHandler([.viewRefresh, .fileMoveToTrash, .fileDeletePermanently], state: { command, context in
            command == .fileMoveToTrash && context.modifiers.contains(.option) ? CommandState(alternate: .fileDeletePermanently) : .enabled
        }) { command, context in
            performed.append(command)
            #expect(context.tab === tab)
            return .performed
        })
        #expect(await dispatcher.perform(.viewRefresh, in: dispatcher.context(for: window, surface: .commandBar)) == .performed)
        #expect(await dispatcher.perform(.fileMoveToTrash, surface: .menuBar, modifiers: [.option]) == .performed)
        #expect(performed == [.viewRefresh, .fileDeletePermanently])
        #expect(dispatcher.recentCommands == [.viewRefresh, .fileDeletePermanently])
        #expect(reported.map(\.0) == [.viewRefresh, .fileDeletePermanently])
    }

    // MARK: A11Y-G121

    @Test func disabledCommandsInvokedByKeyExplainWithTheAlertSound() async throws {
        let (fixture, window, _) = try await setup()
        let dispatcher = fixture.app.dispatcher
        fixture.app.commands.register(BlockCommandHandler([.editPaste], state: { _, _ in
            CommandState(isEnabled: false, toolTip: "Nothing to paste", unavailableMessage: "Nothing to paste")
        }) { _, _ in .performed })
        #expect(await dispatcher.perform(.editPaste, in: dispatcher.context(for: window, surface: .menuBar)) == .unavailable)
        #expect(fixture.fakes.sounds.sounds.isEmpty, "menus and buttons stay silent")
        #expect(await dispatcher.perform(.editPaste, in: dispatcher.context(for: window, surface: .keyboard)) == .unavailable)
        #expect(fixture.fakes.sounds.sounds == ["beep"])
        #expect(fixture.app.feedback.message(for: window.id)?.text == "Nothing to paste")
        #expect(fixture.fakes.announcements.texts.contains("Nothing to paste"))
    }

    // MARK: Appendix A §1.4

    @Test func keysResolveInTheirFocusScope() async throws {
        let (fixture, window, tab) = try await setup()
        let dispatcher = fixture.app.dispatcher
        var performed: [CommandID] = []
        fixture.app.commands.register(BlockCommandHandler([.viewRefresh, .fileMoveToTrash, .fileDeletePermanently]) { command, _ in
            performed.append(command)
            return .performed
        })
        #expect(await dispatcher.performKey(KeyChord("r", [.command]), focus: .itemList, in: window))
        #expect(await dispatcher.performKey(KeyChord(.delete, [.command]), focus: .itemList, in: nil))
        #expect(!(await dispatcher.performKey(KeyChord("j", [.command, .option, .control, .shift]), focus: .itemList, in: window)))
        _ = await tab.navigate(to: .trash)
        #expect(await dispatcher.performKey(KeyChord(.delete, [.command]), focus: .itemList, in: window))
        #expect(performed == [.viewRefresh, .fileMoveToTrash, .fileDeletePermanently])
    }

    // MARK: Titles

    @Test func titlesPreferOverridesThenSelectionsThenCounts() async throws {
        let (fixture, window, tab) = try await setup()
        let dispatcher = fixture.app.dispatcher
        let ids = ["a.png", "b.png"].map { fixture.id("Documents/" + $0) }
        tab.selection.setSelection(ids)
        LocalizationOverride.withLanguage("en") {
            let context = dispatcher.contextMenuContext(tab: tab, targetKind: .file)
            #expect(context.itemCount == 2)
            #expect(dispatcher.title(of: .editUndo, state: CommandState(title: .text("Undo Rename")), context: context) == "Undo Rename")
            #expect(dispatcher.title(of: .editCopy, selection: .standard, state: .enabled, context: context) == "Copy")
            if ContextMenuLayout.targetCountCommands.contains(.editCopy) {
                #expect(dispatcher.title(of: .editCopy, state: .enabled, context: context) == "Copy 2 Items")
            }
            let single = dispatcher.context(for: window, surface: .menuBar)
            #expect(dispatcher.title(of: .viewRefresh, state: .enabled, context: single) == CommandCatalog.title(of: .viewRefresh))
        }
    }

    // MARK: Contexts (VIEWS-G235)

    @Test func contextMenusActOnTheClickedItemOrTheSelection() async throws {
        let (fixture, window, tab) = try await setup()
        let dispatcher = fixture.app.dispatcher
        let a = try #require(tab.contents.item(withID: fixture.id("Documents/a.png")))
        let b = try #require(tab.contents.item(withID: fixture.id("Documents/b.png")))
        let folder = try #require(tab.contents.item(withID: fixture.id("Documents/Folder")))
        tab.selection.setSelection([a.id, b.id])
        #expect(dispatcher.contextMenuContext(tab: tab, targetKind: .file, clickedItem: a).items.map(\.id) == [a.id, b.id])
        let unselected = try #require(tab.contents.item(withID: fixture.id("Documents/Disk.dmg")))
        #expect(dispatcher.contextMenuContext(tab: tab, targetKind: .file, clickedItem: unselected).items.map(\.id) == [unselected.id])
        let background = dispatcher.contextMenuContext(tab: tab, targetKind: .folderBackground)
        #expect(background.items.isEmpty)
        #expect(background.destinationFolder == fixture.url("Documents").standardizedFileURL || background.destinationFolder?.modelPath == fixture.url("Documents").modelPath)
        let pasteInto = dispatcher.contextMenuContext(tab: tab, targetKind: .folder, clickedItem: folder)
        #expect(pasteInto.destinationFolder == folder.url)
        let tabMenu = dispatcher.contextMenuContext(tab: nil, window: window, targetKind: .tab, clickedTabID: tab.id)
        #expect(tabMenu.tab === tab)
        #expect(tabMenu.contextMenuTarget?.kind == .tab)
        #expect(tabMenu.dialogAnchor == .window(window.id))
        #expect(tabMenu.operationOrigin().tabID == tab.id)
    }

    @Test func factsDescribeItemsHistoryAndLocation() async throws {
        let (fixture, window, tab) = try await setup()
        let dispatcher = fixture.app.dispatcher
        tab.selection.setSelection(["a.png", "b.png"].map { fixture.id("Documents/" + $0) })
        var facts = dispatcher.context(for: window, surface: .menuBar).facts
        #expect(facts.isSuperset(of: [.hasSelection, .image, .allImages, .allFiles]))
        #expect(!facts.contains(.canUndo))
        fixture.app.undo.register(undoRecord(.rename, from: "/a", to: "/b"), origin: .none)
        tab.selection.setSelection(["Archive.zip", "Disk.dmg", "Folder"].map { fixture.id("Documents/" + $0) })
        facts = dispatcher.context(for: window, surface: .menuBar).facts
        #expect(facts.isSuperset(of: [.canUndo, .archiveSelected, .diskImagesSelected]))
        #expect(!facts.contains(.allFiles))
        #expect(!facts.contains(.allFolders))
        // CMD-282: every format Mount opens counts as a disk image, a plain file does not.
        let images = ["Disc.toast", "Windows.vhd", "Windows.vhdx", "Install.iso", "Bundle.sparsebundle"]
        fixture.files(images, in: "Documents")
        tab.refresh()
        try await eventuallyOnMain("the images are listed") { images.allSatisfy { tab.contents.snapshot.contains(fixture.id("Documents/" + $0)) } }
        for name in images {
            tab.selection.setSelection([fixture.id("Documents/" + name)])
            #expect(dispatcher.context(for: window, surface: .menuBar).facts.contains(.diskImagesSelected), "\(name)")
        }
        tab.selection.setSelection([fixture.id("Documents/a.png")])
        #expect(!dispatcher.context(for: window, surface: .menuBar).facts.contains(.diskImagesSelected))
        dispatcher.environmentFacts = { [.searchResult] }
        #expect(dispatcher.context(for: window, surface: .menuBar).facts.contains(.searchResult))
        #expect(dispatcher.context(for: window, surface: .menuBar).menuContext.location != nil)
        #expect(dispatcher.context(for: window, surface: .commandBar).commandBarContext != nil)
    }

    /// DEV-072: inside iCloud Drive the "…" menu offers iCloud Settings…, inside another File
    /// Provider domain Open <Provider>; a plain folder offers neither.
    @Test func theSeeMoreMenuOffersTheCloudCommandsOfCloudFolders() async throws {
        let fixture = try await ModelFixture.make()
        _ = fixture.files(["a.txt"], in: "Library/Mobile Documents/com~apple~CloudDocs/Projects")
        _ = fixture.files(["b.txt"], in: "Library/CloudStorage/GoogleDrive-alex@example.com/Shared")
        _ = fixture.files(["c.txt"], in: "Documents")
        func seeMoreCommands(at path: String) async throws -> Set<CommandID> {
            let window = try await fixture.openWindow(at: path)
            let bar = try #require(fixture.app.dispatcher.context(for: window, surface: .commandBar).commandBarContext)
            return Set(CommandBarLayout.seeMoreMenu(for: bar).compactMap { element -> CommandID? in
                if case .item(let item) = element { return item.command }
                return nil
            })
        }
        let iCloud = try await seeMoreCommands(at: "Library/Mobile Documents/com~apple~CloudDocs/Projects")
        #expect(iCloud.contains(.cloudICloudSettings) && !iCloud.contains(.cloudOpenProviderApp))
        let provider = try await seeMoreCommands(at: "Library/CloudStorage/GoogleDrive-alex@example.com/Shared")
        #expect(provider.contains(.cloudOpenProviderApp) && !provider.contains(.cloudICloudSettings))
        let plain = try await seeMoreCommands(at: "Documents")
        #expect(!plain.contains(.cloudICloudSettings) && !plain.contains(.cloudOpenProviderApp))
        #expect(fixture.app.cloudFolderKind(of: fixture.url("Library/Mobile Documents/com~apple~CloudDocs")) == .iCloudDrive)
        #expect(fixture.app.cloudFolderKind(of: fixture.url("Library/CloudStorage")) == nil, "the CloudStorage folder itself is no domain")
    }

    @Test func itemFactsOfLinks() {
        var broken = FileItem.file("/x/Old", kind: .alias)
        broken.linkTarget = nil
        var folderAlias = FileItem.file("/x/Projects alias", kind: .alias, flags: [.linkTargetIsDirectory])
        folderAlias.linkTarget = URL(filePath: "/Projects")
        #expect(CommandFacts.itemFacts(of: [broken]).contains(.brokenAlias))
        #expect(CommandFacts.itemFacts(of: [folderAlias]).contains(.aliasTargetIsFolder))
        #expect(CommandFacts.itemFacts(of: []).isEmpty)
        #expect(CommandFacts.itemFacts(of: [FileItem.folder("/x/F")]).contains(.allFolders))
    }
}
