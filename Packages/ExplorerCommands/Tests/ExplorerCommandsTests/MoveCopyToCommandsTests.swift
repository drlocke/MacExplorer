import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Move To ▸ and Copy To ▸ (OPS-017, OPS-018, OPS-019, A11Y-G042).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct MoveCopyToCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["a.txt", "b.txt"], in: "Documents")
        try fixture.realFolder("Projects")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        try await fixture.select(["Documents/a.txt", "Documents/b.txt"], in: tab)
        return (fixture, window, tab)
    }

    private func items(_ entries: [CommandMenuEntry]) -> [CommandMenuEntry] { entries.filter { $0.kind == .item } }

    @Test func theMenusListOtherTabsPinsRecentAndStandardFoldersThenChooseLocation() async throws {
        let (fixture, window, tab) = try await setup()
        window.openTab(at: fixture.location("Projects"), activate: false)
        let context = fixture.context()
        let entries = await fixture.handlers.menus.entries(for: .destinations, parent: .editMoveTo, in: context)
        let paths = items(entries).compactMap { entry -> String? in
            if case .url(let url)? = entry.payload { return url.lastPathComponent }
            return nil
        }
        #expect(paths.first == "Projects", "the other open tabs' folders come first")
        #expect(Set(paths).isSuperset(of: ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"]))
        #expect(Set(paths).count == paths.count, "each destination once")
        #expect(entries.last?.command == .editMoveToFolder)
        #expect(entries.dropLast().last?.kind == .separator)
        let documents = try #require(items(entries).first { $0.payload == .url(fixture.folderURL("Documents")) || $0.title == "Documents" })
        #expect(!documents.isEnabled, "moving into the items' own folder does nothing")
        let copy = await fixture.handlers.menus.entries(for: .destinations, parent: .editCopyTo, in: context)
        #expect(items(copy).allSatisfy { $0.command == .editCopyTo || $0.command == .editCopyToFolder })
        #expect(items(copy).first { $0.title == "Documents" }?.isEnabled ?? true, "copying into the own folder uses copy naming")
        _ = tab
    }

    @Test func choosingAnEntryMovesTheSelectionAndRemembersTheDestination() async throws {
        let (fixture, _, _) = try await setup()
        let projects = fixture.folderURL("Projects")
        #expect(fixture.state(.editMoveTo).isEnabled)
        #expect(await fixture.perform(.editMoveTo, payload: .url(projects)) == .performed)
        guard case .move(let sources, let destination)? = fixture.lastIntent else {
            Issue.record("expected a move")
            return
        }
        #expect(sources.count == 2)
        #expect(destination == projects)
        #expect(fixture.app.stores.recentDestinations.storedDestinations.first?.operation == .moveTo)
        #expect(await fixture.perform(.editCopyTo, payload: .url(projects)) == .performed)
        guard case .copy? = fixture.lastIntent else {
            Issue.record("expected a copy")
            return
        }
        let entries = await fixture.handlers.menus.entries(for: .destinations, parent: .editCopyTo, in: fixture.context())
        #expect(entries.contains { $0.payload == .url(projects) }, "a used destination is listed (shared list)")
    }

    @Test func chooseLocationOpensThePickerWithTheRecentDestinations() async throws {
        let (fixture, _, _) = try await setup()
        let projects = fixture.folderURL("Projects")
        await fixture.perform(.editCopyTo, payload: .url(projects))
        fixture.dialogs.chosenFolder = fixture.folderURL("Desktop")
        #expect(await fixture.perform(.editMoveToFolder) == .performed)
        guard case .chooseFolder(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the folder picker")
            return
        }
        #expect(request.purpose == .moveTo)
        #expect(request.itemCount == 2)
        #expect(request.itemName == nil, "several items are counted, not named")
        #expect(request.recentDestinations.map(\.lastPathComponent) == ["Projects"])
        guard case .move(_, let destination)? = fixture.lastIntent else {
            Issue.record("expected a move")
            return
        }
        #expect(destination.lastPathComponent == "Desktop")
        fixture.dialogs.chosenFolder = nil
        #expect(await fixture.perform(.editCopyToFolder) == .cancelled)
    }

    @Test func thePickerNamesASingleItem() async throws {
        let (fixture, window, _) = try await setup()
        let tab = try #require(window.activeTab)
        let item = try #require(tab.selection.selectedItems.first)
        tab.selection.setSelection([item.id], focus: item.id)
        fixture.dialogs.chosenFolder = nil
        await fixture.perform(.editCopyToFolder)
        guard case .chooseFolder(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the folder picker")
            return
        }
        #expect(request.purpose == .copyTo)
        #expect(request.itemName == item.displayName, "OPS-018: “Select the place where you want to copy “a.txt””")
    }

    @Test func theCommandsNeedItemsAndHaveNoDefaultKeys() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        #expect(!fixture.state(.editMoveTo).isEnabled)
        #expect(!fixture.state(.editCopyToFolder).isEnabled)
        for id in [CommandID.editMoveTo, .editCopyTo] {
            #expect(KeyBindingPreset.windows.bindings(for: id).isEmpty)
            #expect(KeyBindingPreset.finder.bindings(for: id).isEmpty)
        }
    }
}
