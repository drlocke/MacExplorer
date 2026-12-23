import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Workspaces (TAB-085) and their management (TAB-086).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct WorkspaceCommandsTests {
    /// A window on Documents and the workspaces "Taxes" (Downloads, Pictures) and "Website"
    /// (Music); the window shows neither.
    private func setup() async throws -> (CommandFixture, WindowModel, [Workspace]) {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let list = [("Taxes", ["Downloads", "Pictures"]), ("Website", ["Music"])].map { name, folders in
            Workspace(name: name, tabs: folders.map { TabState(history: NavigationHistory(location: fixture.location($0))) })
        }
        for workspace in list { fixture.app.stores.workspaces.save(workspace) }
        return (fixture, window, list)
    }

    private func rowContext(_ fixture: CommandFixture, _ window: WindowModel, _ workspace: Workspace, payload: CommandPayload? = nil) throws -> CommandContext {
        var context = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .navigationWorkspace)
        context.clickedItem = WorkspaceItems.item(for: workspace)
        context.payload = payload
        return context
    }

    private func names(_ window: WindowModel) -> [String] { window.tabs.map { $0.location.folderURL?.lastPathComponent ?? "?" } }

    @Test func theShortcutsFollowTheListAndCarryTheNames() async throws {
        let (fixture, window, list) = try await setup()
        #expect(fixture.title(.workspaceSelect1, in: fixture.context()) == "Taxes")
        #expect(fixture.title(.workspaceSelect2, in: fixture.context()) == "Website")
        #expect(fixture.state(.workspaceSelect3).isHidden)
        #expect(await fixture.perform(.workspaceSelect1, surface: .keyboard) == .performed)
        #expect(names(window) == ["Downloads", "Pictures"])
        #expect(window.workspaceID == list[0].id)
        #expect(fixture.state(.workspaceSelect1).checkState == .on)
        #expect(await fixture.perform(.workspaceSelect2) == .performed)
        #expect(names(window) == ["Music"])
    }

    @Test func savingStartsTheRenameOrReportsTheName() async throws {
        let (fixture, window, _) = try await setup()
        #expect(await fixture.perform(.workspaceSaveTabs) == .performed)
        let saved = try #require(fixture.app.stores.workspaces.workspaces.last)
        #expect(saved.name == "Documents")
        #expect(fixture.chrome(window).renamedWorkspaces == [saved.id])
        fixture.chrome(window).showsWorkspaceRows = false
        await fixture.perform(.workspaceSaveTabs)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.workspaceSaved("Documents 2"))
    }

    @Test func aRowIsRenamedMovedAndGetsASymbol() async throws {
        let (fixture, window, list) = try await setup()
        let store = fixture.app.stores.workspaces
        let dispatcher = fixture.app.dispatcher
        #expect(await dispatcher.perform(.workspaceRename, in: try rowContext(fixture, window, list[0], payload: .string("Taxes 2026"))) == .performed)
        #expect(await dispatcher.perform(.workspaceSymbol, in: try rowContext(fixture, window, list[0], payload: .string("percent"))) == .performed)
        #expect(await dispatcher.perform(.workspaceMoveDown, in: try rowContext(fixture, window, list[0])) == .performed)
        #expect(store.workspaces.map(\.name) == ["Website", "Taxes 2026"])
        #expect(store.workspaces.last?.symbolName == "percent")
        #expect(!dispatcher.state(of: .workspaceMoveDown, in: try rowContext(fixture, window, list[0])).isEnabled)
        let symbols = await fixture.handlers.menus.entries(for: .workspaceSymbols, parent: .workspaceSymbol, in: try rowContext(fixture, window, list[0]))
        #expect(symbols.count == Workspace.symbolNames.count)
        #expect(symbols.filter { $0.check == .on }.map(\.symbolName) == ["percent"])
        #expect(Set(symbols.map(\.title)).count == symbols.count, "every symbol has its own name")
    }

    @Test func updateReplacesTheSavedTabs() async throws {
        let (fixture, window, list) = try await setup()
        #expect(!fixture.state(.workspaceUpdate).isEnabled, "the window shows no workspace")
        await fixture.perform(.workspaceSelect2)
        window.openTab(at: fixture.location("Desktop"))
        #expect(fixture.title(.workspaceUpdate, in: fixture.context()) == CommandTexts.updateWorkspace("Website"))
        #expect(await fixture.perform(.workspaceUpdate) == .performed)
        #expect(fixture.app.stores.workspaces.workspace(list[1].id)?.tabs.count == 2)
    }

    @Test func deletingAsksFirstAndKeepsTheTabs() async throws {
        let (fixture, window, list) = try await setup()
        await fixture.perform(.workspaceSelect1)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.workspaceDelete) == .cancelled)
        #expect(fixture.app.stores.workspaces.workspaces.count == 2)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "delete") }
        #expect(await fixture.perform(.workspaceDelete) == .performed)
        #expect(fixture.app.stores.workspaces.workspaces.map(\.id) == [list[1].id])
        #expect(names(window) == ["Downloads", "Pictures"])
        #expect(!fixture.state(.workspaceDelete).isEnabled)
    }

    @Test func aWorkspaceOpensInANewWindow() async throws {
        let (fixture, window, list) = try await setup()
        #expect(await fixture.app.dispatcher.perform(.workspaceOpenInNewWindow, in: try rowContext(fixture, window, list[1])) == .performed)
        #expect(fixture.app.windows.count == 2)
        #expect(names(window) == ["Documents"])
    }
}
