import ExplorerCore
import ExplorerStores
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Saving the tabs of a window as a workspace and switching between them (TAB-085).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct WorkspaceTests {
    private func names(_ window: WindowModel) -> [String] { window.tabs.map { $0.location.folderURL?.lastPathComponent ?? "?" } }

    /// A window with the tabs "A | B" and "C", the second one active, saved as a workspace.
    private func setup() async throws -> (fixture: ModelFixture, window: WindowModel, workspace: Workspace) {
        let fixture = try await ModelFixture.make()
        for name in ["A", "B", "C", "D"] { fixture.fileSystem.addFolder(fixture.home + "/" + name) }
        let window = try await fixture.openWindow(at: "A")
        window.openSplit(at: fixture.location("B"))
        let last = window.openTab(at: fixture.location("C"))
        try await eventuallyOnMain { last.directory != nil && last.resolvedView.context != nil }
        let workspace = try #require(window.saveWorkspace())
        return (fixture, window, workspace)
    }

    @Test func savingKeepsTheTabsAndNamesTheWorkspaceAfterTheActiveFolder() async throws {
        let (fixture, window, workspace) = try await setup()
        #expect(workspace.name == "C")
        #expect(workspace.tabs.count == 2)
        #expect(workspace.selectedIndex == 1)
        #expect(workspace.tabs[0].split?.companion.history.current.location == fixture.location("B"))
        #expect(window.workspaceID == workspace.id)
        #expect(window.saveWorkspace()?.name == "C 2", "a second one gets a number")
        #expect(fixture.app.stores.workspaces.workspaces.count == 2)
    }

    @Test func openingReplacesEveryTabAndRestoresTheSecondFolder() async throws {
        let (fixture, window, workspace) = try await setup()
        let other = try await fixture.openWindow(at: "D")
        let old = try #require(other.activeTab)
        other.openWorkspace(workspace)
        #expect(names(other) == ["A", "C"])
        #expect(other.activeStripTab === other.tabs[1])
        #expect(other.tabs[0].split?.companion.location == fixture.location("B"))
        #expect(other.workspace?.id == workspace.id)
        #expect(old.closeReason == .user)
        #expect(other.tabs.allSatisfy { $0.window === other })
        // The tabs are copies: the window that saved them keeps its own.
        #expect(Set(other.allTabs.map(\.id)).isDisjoint(with: window.allTabs.map(\.id)))
    }

    @Test func tabsThatAreNotSavedCanBeReopened() async throws {
        let (fixture, _, workspace) = try await setup()
        let other = try await fixture.openWindow(at: "D")
        other.openWorkspace(workspace)
        #expect(fixture.app.reopenClosedItem())
        #expect(names(other).contains("D"))
    }

    @Test func leavingAnUnchangedWorkspaceLeavesNothingToReopen() async throws {
        let (fixture, window, workspace) = try await setup()
        window.openWorkspace(workspace)
        #expect(!fixture.app.reopenClosedItem())
        #expect(names(window) == ["A", "C"])
    }

    @Test func aWorkspaceChangesOnlyWhenItIsUpdated() async throws {
        let (fixture, window, workspace) = try await setup()
        window.openTab(at: fixture.location("D"))
        #expect(fixture.app.stores.workspaces.workspace(workspace.id)?.tabs.count == 2)
        fixture.app.stores.workspaces.rename(workspace.id, to: "Taxes")
        window.updateWorkspace(try #require(window.workspace))
        let updated = try #require(window.workspace)
        #expect(updated.tabs.count == 3)
        #expect(updated.name == "Taxes")
        #expect(fixture.app.stores.workspaces.workspaces.count == 1)
    }

    @Test func theViewOfEachFolderComesBack() async throws {
        let (fixture, window, _) = try await setup()
        let tab = try #require(window.activeTab)
        tab.updateView { $0.layout = .largeIcons }
        let workspace = try #require(window.saveWorkspace())
        #expect(workspace.view(for: fixture.location("C"))?.settings.layout == .largeIcons)
        tab.updateView { $0.layout = .details }
        window.openWorkspace(workspace)
        let restored = try #require(window.activeTab)
        try await eventuallyOnMain("the saved view is applied") { restored.viewSettings.layout == .largeIcons }
    }

    @Test func aWorkspaceOpensInANewWindow() async throws {
        let (fixture, window, workspace) = try await setup()
        let opened = try #require(fixture.app.openWorkspaceInNewWindow(workspace))
        #expect(opened !== window)
        #expect(names(opened) == ["A", "C"])
        #expect(opened.activeStripTab === opened.tabs[1])
        #expect(opened.workspaceID == workspace.id)
    }

    @Test func theSessionRemembersTheWorkspaceAndADeletedOneIsForgotten() async throws {
        let (fixture, window, workspace) = try await setup()
        let restored = WindowModel(state: window.makeState(), app: fixture.app)
        #expect(restored.workspace?.id == workspace.id)
        fixture.app.stores.workspaces.remove(workspace.id)
        #expect(restored.workspace == nil)
        #expect(names(restored) == ["A", "C"], "the tabs stay")
    }

    @Test func theNavigationTreeListsTheWorkspacesBelowTheTrash() async throws {
        let (fixture, window, workspace) = try await setup()
        let tree = window.navigationTree
        tree.workspacesChanged()
        let heading = NavigationTreeModel.workspacesHeadingID
        let roots = tree.rootNodes.map(\.id)
        let own = try #require(roots.firstIndex(of: heading))
        let trash = try #require(tree.rootNodes.firstIndex { $0.kind == .trash })
        #expect(own == trash + 1)
        #expect(tree.isExpanded(heading), "saving a workspace unfolded the section")
        #expect(tree.children(of: heading).map(\.kind) == [.workspace, .saveWorkspace])
        let row = try #require(tree.node(NavigationTreeModel.nodeID(ofWorkspace: workspace.id)))
        #expect(row.title == "C")
        #expect(WorkspaceItems.workspaceID(of: row.item) == workspace.id)
        _ = fixture.app.stores.settings.set(false, for: AppSettings.Keys.navigationPaneShowWorkspaces)
        try await eventuallyOnMain { !fixture.app.settings[AppSettings.Keys.navigationPaneShowWorkspaces] }
        tree.workspacesChanged()
        #expect(!tree.rootNodes.contains { $0.id == heading })
    }
}
