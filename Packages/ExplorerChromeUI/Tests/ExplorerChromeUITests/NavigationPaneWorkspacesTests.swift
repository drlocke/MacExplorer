import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The Workspaces section of the navigation pane (TAB-085, TAB-086).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct NavigationPaneWorkspacesTests {
    private func setup() async throws -> (ChromeFixture, WindowModel, NavigationPaneViewController, Workspace) {
        let fixture = try await ChromeFixture.make()
        let workspace = Workspace(name: "Taxes", symbolName: "percent", tabs: [TabState(history: NavigationHistory(location: fixture.location("Downloads")))])
        fixture.app.stores.workspaces.save(workspace)
        fixture.app.setNavigationSection(.workspaces, expanded: true)
        let log = fixture.log
        fixture.app.commands.register(BlockCommandHandler([.workspaceOpen, .workspaceOpenInNewWindow, .workspaceSaveTabs, .workspaceRename, .workspaceDelete],
                                                          state: { _, _ in .enabled }, perform: { command, context in
            log.record(command, context: context)
            return .performed
        }))
        let (window, pane) = try await fixture.navigationPane(at: "Documents")
        _ = try await pane.waitForVisibleNode(kind: .workspace, title: "Taxes")
        return (fixture, window, pane, workspace)
    }

    @Test func aRowShowsItsSymbolAndShortcutAndTheOpenOneIsMarked() async throws {
        let (_, window, pane, workspace) = try await setup()
        let cell = try pane.cell(of: try pane.visibleNode(kind: .workspace))
        #expect(cell.titleField.stringValue == "Taxes")
        #expect(cell.shortcutLabel.stringValue == "⌥⇧⌘1")
        #expect(!cell.shortcutLabel.isHidden)
        #expect(cell.iconView.image != nil)
        window.openWorkspace(workspace)
        try await eventuallyOnMain("the open workspace is marked") {
            ((try? pane.cell(of: pane.visibleNode(kind: .workspace)))?.accessibilityValue() as? String)?.contains(loc("navigationPane.workspace.open")) == true
        }
    }

    @Test func aClickOpensTheWorkspaceAndTheSelectionStaysOnTheFolder() async throws {
        let (fixture, _, pane, workspace) = try await setup()
        let row = try pane.visibleRow(of: try pane.visibleNode(kind: .workspace))
        pane.notePointerSelection()
        pane.outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        try await eventuallyOnMain("workspace.open") { fixture.log.last(.workspaceOpen) != nil }
        #expect(fixture.log.last(.workspaceOpen)?.items.first.flatMap(WorkspaceItems.workspaceID) == workspace.id)
        #expect(pane.selectedNode?.kind != .workspace)
    }

    @Test func theArrowKeysNeverReplaceTheTabs() async throws {
        let (fixture, _, pane, _) = try await setup()
        pane.outlineView.selectRowIndexes(IndexSet(integer: try pane.visibleRow(of: try pane.visibleNode(kind: .workspace))), byExtendingSelection: false)
        fixture.scheduler.advance(by: NavigationPaneViewController.keyboardNavigationDelay * 2)
        await fixture.settle()
        #expect(fixture.log.last(.workspaceOpen) == nil)
        #expect(pane.selectedNode?.kind == .workspace)
    }

    @Test func theLastRowSavesTheTabs() async throws {
        let (fixture, _, pane, _) = try await setup()
        let row = try pane.visibleRow(of: try pane.visibleNode(kind: .saveWorkspace))
        pane.notePointerSelection()
        pane.outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        try await eventuallyOnMain("workspace.saveTabs") { fixture.log.last(.workspaceSaveTabs) != nil }
    }

    @Test func renamingInTheRowSendsTheNewName() async throws {
        let (fixture, _, pane, _) = try await setup()
        let node = try pane.visibleNode(kind: .workspace)
        #expect(pane.perform(.workspaceRename, on: node, surface: .contextMenu))
        let field = try #require(pane.activeRenameField)
        #expect(field.stringValue == "Taxes")
        pane.fileNameTextField(field, didEndEditing: "Taxes 2026", with: .commit)
        try await eventuallyOnMain("workspace.rename") { fixture.log.last(.workspaceRename) != nil }
        #expect(fixture.log.last(.workspaceRename)?.payload == .string("Taxes 2026"))
    }
}
