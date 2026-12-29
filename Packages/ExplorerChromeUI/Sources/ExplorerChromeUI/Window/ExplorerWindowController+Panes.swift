import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The pane operations the window offers to the commands (through the app until the Model's
/// `ChromeControlling` contract names them): the context menu of the focused chrome element
/// (⇧⌘M, ⇧F10, the Menu key; MENUS-G20, CMD-336), Expand to Current Folder (PANE-021) and
/// renaming the selected tree node (PANE-025).
public extension ExplorerWindowController {
    /// Opens the context menu of the focused chrome element: the selected navigation-pane node,
    /// the command bar, the status bar or the active tab. Returns `false` when the focus is in
    /// the content (the browser view shows its own menu) or outside the areas.
    @discardableResult
    func showContextMenuForFocusedElement() -> Bool {
        switch currentFocusStop {
        case .navigationPane?:
            panes.navigationPane.showContextMenuForSelection()
        case .commandBar?:
            panes.commandBar.showContextMenu(event: nil)
        case .statusBar?:
            panes.statusBar.showContextMenu(invocation: .keyboard(anchorRect: panes.statusBar.bounds, modifierFlags: []))
        case .tabStrip?:
            guard let tabID = windowModel.activeTabID else { return false }
            showTabContextMenu(for: tabID)
        default:
            return false
        }
        return true
    }

    /// Expand to Current Folder (PANE-021): reveals a location in the tree (expanding the
    /// ancestors), optionally expands its row one level, selects it and gives the tree focus.
    /// Returns whether a row was found. Shows the navigation pane's row only when the pane is
    /// visible.
    @discardableResult
    func revealInNavigationPane(_ location: Location, expandsTarget: Bool = true, focuses: Bool = true) async -> Bool {
        let pane = panes.navigationPane
        // The command may have just turned the pane on: apply the setting before revealing.
        if panes.navigationItem.isCollapsed, windowModel.app.settings[AppSettings.Keys.uiNavigationPaneVisible] { panes.visibilityChanged() }
        guard !panes.navigationItem.isCollapsed, let id = await pane.tree.reveal(location) else { return false }
        if expandsTarget, let node = pane.tree.node(id), node.isExpandable { await pane.tree.expandAndWait(id) }
        pane.select(nodeID: id, scrolls: true)
        if focuses { _ = pane.focusTree() }
        return true
    }

    /// Starts renaming the selected navigation-pane node in place (F2 while the tree has focus,
    /// Rename in the tree's menu; PANE-025). A volume row edits its label when Rename Volume…
    /// is enabled for it (DEV-016, PANE-031); the commit performs `file.rename` with the typed
    /// name. Returns whether a rename started.
    @discardableResult
    func beginRenamingWorkspace(_ id: UUID) -> Bool {
        guard app.settings[AppSettings.Keys.uiNavigationPaneVisible] else { return false }
        let pane = panes.navigationPane
        let tree = windowModel.navigationTree
        tree.workspacesChanged()
        if !tree.isExpanded(NavigationTreeModel.workspacesHeadingID) { tree.expand(NavigationTreeModel.workspacesHeadingID, byUser: false) }
        guard let node = tree.node(NavigationTreeModel.nodeID(ofWorkspace: id)) else { return false }
        pane.beginRename(node)
        return pane.renamingNodeID == node.id
    }

    /// Starts renaming a server or a group in its row (SRV-002).
    func beginRenamingServerEntry(_ target: ServerTarget) -> Bool {
        guard app.settings[AppSettings.Keys.uiNavigationPaneVisible] else { return false }
        let pane = panes.navigationPane
        let tree = windowModel.navigationTree
        tree.serversChanged()
        guard let id = tree.nodeID(of: target) else { return false }
        if !tree.isExpanded(NavigationTreeModel.serversHeadingID) { tree.expand(NavigationTreeModel.serversHeadingID, byUser: false) }
        if let parent = tree.parentID(of: id), !tree.isExpanded(parent) { tree.expand(parent) }
        guard let node = tree.node(id) else { return false }
        pane.beginRename(node)
        return pane.renamingNodeID == node.id
    }

    func renameSelectedNavigationNode() -> Bool {
        let pane = panes.navigationPane
        guard let node = pane.selectedNode else { return false }
        if node.kind == .volume {
            guard pane.volumeRenameState(node).isEnabled else { return false }
        } else {
            guard node.capabilities.canRename else { return false }
        }
        pane.beginRename(node)
        return pane.renamingNodeID == node.id
    }
}
