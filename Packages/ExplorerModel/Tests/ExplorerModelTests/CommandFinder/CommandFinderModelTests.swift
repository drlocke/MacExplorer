import ExplorerCore
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Find Command or Folder… (PAL-001 … PAL-006): entries, availability, the context of the moment
/// before the panel opened, and what choosing an entry does.
@MainActor
@Suite(.timeLimit(.minutes(5)), .limitedConcurrency) struct CommandFinderModelTests {
    /// The commands a handler of the test performed, with their contexts.
    @MainActor
    private final class Log {
        var performed: [(command: CommandID, context: CommandContext)] = []
        var result: CommandResult = .performed
        var last: (command: CommandID, context: CommandContext)? { performed.last }
    }

    /// A window on Documents; `file.rename` needs a selection, `edit.paste` says why it is off.
    private func setup(settings: [String: SettingValue] = [:]) async throws -> (ModelFixture, WindowModel, Log) {
        let fixture = try await ModelFixture.make(settings: settings)
        fixture.files(["Report.txt"], in: "Documents")
        let window = try await fixture.openWindow(at: "Documents")
        let log = Log()
        fixture.app.commands.register(BlockCommandHandler([.fileRename, .fileNewFolder, .editPaste, .viewHiddenItems, .goFindCommandOrFolder, .goGoToFolder,
                                                           .searchRecentSearches, .workspaceOpen], state: { command, context in
            switch command {
            case .fileRename: CommandState(isEnabled: !context.items.isEmpty)
            case .editPaste: CommandState(isEnabled: false, unavailableMessage: "The clipboard is empty.")
            case .viewHiddenItems: .toggle(true)
            default: .enabled
            }
        }, perform: { command, context in
            log.performed.append((command, context))
            return log.result
        }))
        return (fixture, window, log)
    }

    private func finder(_ fixture: ModelFixture, _ window: WindowModel, _ text: String = "") -> CommandFinderModel {
        fixture.app.makeCommandFinder(for: fixture.app.dispatcher.context(for: window, surface: .menuBar, focus: .window), text: text)
    }

    private func result(_ finder: CommandFinderModel, _ kind: CommandFinderEntry.Kind, _ key: String) -> CommandFinderResult? {
        finder.results.first { $0.id == .init(kind, key) }
    }

    @Test func commandsAreDimmedWithTheirReasonAfterAvailableOnes() async throws {
        let (fixture, window, _) = try await setup()
        let paste = finder(fixture, window, "paste")
        let entry = try #require(result(paste, .command, CommandID.editPaste.rawValue))
        #expect(!entry.isAvailable)
        #expect(entry.availability.reason == "The clipboard is empty.")
        #expect(await paste.run(entry) == .unavailable, "it cannot be run")
        #expect(fixture.app.stores.commandUsage.storedEntries.isEmpty)
        paste.end()
        for section in finder(fixture, window, "n").sections {
            let available = section.results.map(\.isAvailable)
            #expect(available == available.sorted { $0 && !$1 }, "available ones first")
        }
    }

    @Test func commandsRunWithTheSelectionOfTheMomentBeforeThePanelOpened() async throws {
        let (fixture, window, log) = try await setup()
        let tab = try #require(window.activeTab)
        let none = finder(fixture, window, "rename")
        #expect(result(none, .command, CommandID.fileRename.rawValue)?.isAvailable == false)
        none.end()
        let id = fixture.id("Documents/Report.txt")
        tab.selection.setSelection([id], focus: id, anchor: id)
        let some = finder(fixture, window, "rename")
        let rename = try #require(some.selectedResult)
        #expect(rename.id == .init(.command, CommandID.fileRename.rawValue))
        #expect(await some.run(rename) == .performed)
        #expect(log.last?.command == .fileRename)
        #expect(log.last?.context.items.map(\.id) == [id])
        #expect(log.last?.context.tab === tab)
    }

    @Test func aSwitchedOnCommandHasACheckMarkAndItsShortcut() async throws {
        let (fixture, window, _) = try await setup()
        let model = finder(fixture, window, "hidden items")
        let entry = try #require(result(model, .command, CommandID.viewHiddenItems.rawValue))
        #expect(entry.availability.isOn)
        #expect(model.shortcut(of: entry.entry) == fixture.app.keyBindings.displayString(for: .viewHiddenItems, inTrash: false))
    }

    @Test func foldersOpenInTheTabOrInANewOne() async throws {
        let (fixture, window, log) = try await setup()
        let model = finder(fixture, window, "downloads")
        let folder = try #require(model.selectedResult)
        #expect(folder.id.kind == .folder)
        #expect(folder.title == CommandCatalog.title(of: .goDownloads))
        #expect(model.opensInNewTab(folder))
        #expect(await model.run(folder) == .performed)
        #expect(log.last?.command == .goFindCommandOrFolder)
        guard case .location(let location)? = log.last?.context.payload else { Issue.record("no location"); return }
        #expect(location.folderURL?.lastPathComponent == "Downloads")
        #expect(log.last?.context.modifiers.contains(.command) == false)
        _ = await model.run(folder, inNewTab: true)
        #expect(log.last?.context.modifiers == .command)
        #expect(model.completion?.hasSuffix("/") == true, "Tab puts the path of the folder into the field")
    }

    @Test func tabsWorkspacesAndSettingsAreFound() async throws {
        let (fixture, window, log) = try await setup()
        let other = window.openTab(at: fixture.location("Music"), activate: false)
        let workspace = Workspace(name: "Zebra", tabs: [TabState(history: NavigationHistory(location: fixture.location("Pictures")))])
        fixture.app.stores.workspaces.save(workspace)
        let destination = SettingsDestination(id: "general.quux", target: .settings(.general, section: "general.tabs", row: "general.quux"), title: "Quux of tabs",
                                              path: "General ▸ Tabs", symbolName: "gearshape", otherTitles: ["Quux der Tabs"], keywords: ["Fnord"])
        fixture.dialogs.destinations = [destination]

        let tabs = finder(fixture, window, "music")
        let tab = try #require(result(tabs, .tab, other.id.uuidString))
        _ = await tabs.run(tab)
        #expect(log.last?.context.payload == .tab(other.id))
        let shown = try #require(window.activeTab)
        #expect(!tabs.results.contains { $0.id == .init(.tab, shown.id.uuidString) }, "the shown tab is not offered")

        let workspaces = finder(fixture, window, "zebra")
        _ = await workspaces.run(try #require(workspaces.selectedResult))
        #expect(log.last?.command == .workspaceOpen)
        #expect(log.last?.context.clickedItem.flatMap(WorkspaceItems.workspaceID) == workspace.id)

        for text in ["quux", "der tabs", "fnord"] {
            let settings = finder(fixture, window, text)
            let entry = try #require(result(settings, .setting, destination.id), "\(text)")
            _ = await settings.run(entry)
        }
        #expect(fixture.dialogs.shownDestinations == [destination, destination, destination])
    }

    @Test func theLastRowHandsTheTextToTheSearch() async throws {
        let (fixture, window, log) = try await setup()
        let model = finder(fixture, window, "zzzyyx")
        #expect(model.results.map(\.id.kind) == [.search])
        _ = await model.run(try #require(model.selectedResult))
        #expect(log.last?.command == .searchRecentSearches)
        #expect(log.last?.context.payload == .string("zzzyyx"))
        #expect(fixture.app.stores.commandUsage.storedEntries.isEmpty, "the typed text is not remembered")
    }

    @Test func aTypedPathGoesThroughTheAddressResolver() async throws {
        let (fixture, window, log) = try await setup()
        let model = finder(fixture, window, "~/Down")
        #expect(model.results.map(\.id.kind) == [.address])
        model.addressCompletions = { text in
            [CommandFinderAddress(title: "Downloads", detail: "", text: text + "loads", icon: .symbol("folder"))]
        }
        try await eventuallyOnMain { model.results.first?.title == "Downloads" }
        #expect(model.completion == "~/Downloads")
        _ = await model.run(try #require(model.selectedResult), inNewTab: true)
        #expect(log.last?.command == .goGoToFolder)
        #expect(log.last?.context.payload == .string("~/Downloads"))
        #expect(log.last?.context.modifiers == .command)
        #expect(fixture.app.stores.commandUsage.storedEntries.isEmpty)
    }

    @Test func usedEntriesAreOfferedInTheEmptyFieldUntilTheHistoryIsCleared() async throws {
        let (fixture, window, _) = try await setup()
        let first = finder(fixture, window)
        #expect(first.sections.map(\.content) == [.suggestions])
        first.text = "new folder"
        _ = await first.run(try #require(result(first, .command, CommandID.fileNewFolder.rawValue)))
        first.end()

        let second = finder(fixture, window)
        #expect(second.sections.first?.content == .recent)
        #expect(second.sections.first?.results.map(\.id) == [.init(.command, CommandID.fileNewFolder.rawValue)])
        let suggested = second.sections.dropFirst().flatMap(\.results).map(\.id)
        #expect(!suggested.contains(.init(.command, CommandID.fileNewFolder.rawValue)), "not twice")
        second.end()

        fixture.app.clearHistory()
        #expect(finder(fixture, window).sections.map(\.content) == [.suggestions])
    }

    @Test func cancelledCommandsCountAsUsedAndFailedOnesDoNot() async throws {
        let (fixture, window, log) = try await setup()
        let model = finder(fixture, window, "new folder")
        let entry = try #require(result(model, .command, CommandID.fileNewFolder.rawValue))
        log.result = .unavailable
        _ = await model.run(entry)
        #expect(fixture.app.stores.commandUsage.storedEntries.isEmpty)
        log.result = .cancelled
        _ = await model.run(entry)
        #expect(fixture.app.stores.commandUsage.recentKeys == [entry.id.description])
    }

    @Test func theMarkStopsAtBothEndsAndStartsAgainWithNewText() async throws {
        let (fixture, window, _) = try await setup()
        let model = finder(fixture, window, "folder")
        let count = model.results.count
        #expect(count > 2)
        #expect(model.selectedIndex == 0)
        model.moveSelection(by: -1)
        #expect(model.selectedIndex == 0)
        model.moveSelection(by: count + 10)
        #expect(model.selectedIndex == count - 1)
        model.text = "folders"
        #expect(model.selectedResult?.isAvailable == true)
        #expect(model.selectedIndex == 0)
    }

    @Test func itemsOfFilledMenusRunWithTheirPayload() async throws {
        let (fixture, window, log) = try await setup()
        fixture.app.commandFinder.menuItems = { list, _ in
            guard list.source == .templates else { return [] }
            return [CommandFinderMenuItem(command: .fileNewFolder, payload: .string("Invoice"), title: "Qwertz Invoice")]
        }
        let model = finder(fixture, window, "qwertz")
        try await eventuallyOnMain { model.results.contains { $0.id.kind == .command } }
        let entry = try #require(model.results.first)
        #expect(entry.title.hasSuffix("Qwertz Invoice"))
        #expect(await model.run(entry) == .performed)
        #expect(log.last?.context.payload == .string("Invoice"))
    }
}
