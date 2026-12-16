import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// Expanding and collapsing folder rows in Details (VIEWS-G230, VIEWS-G231). The state is the
/// tab's ``TabModel/expandedFolders`` through the Model's ``InlineExpansion``; the keys go
/// through the dispatcher (View ▸ Expand Folder, Collapse Folder, Expand All Subfolders, Collapse
/// All Folders act on the selection), with the same behaviour implemented here when no command
/// handler is installed.
extension BrowserContext {
    /// The tab's inline expansion while the active layout shows disclosure triangles.
    var inlineExpansion: InlineExpansion? {
        guard surface?.handlesDisclosureKeys == true else { return nil }
        return tab.inlineExpansion
    }

    /// An item of the tab at any level: the snapshot's, else a row the surface shows (the
    /// children of expanded folders in Details).
    func item(withID id: ItemID) -> FileItem? {
        tab.contents.item(withID: id) ?? surface?.shownItem(withID: id) ?? tab.selection.rowSource?.item(withID: id)
    }

    /// A click on a folder row's chevron (VIEWS-G230): expands or collapses the row without
    /// touching the selection; ⌥ expands every descendant (within the limits of VIEWS-G232) or
    /// collapses them and forgets their expansion.
    func toggleDisclosure(of id: ItemID, recursive: Bool) {
        guard let expansion = inlineExpansion, let item = item(withID: id), expansion.isExpandable(item) else { return }
        let expanded = expansion.isExpanded(id)
        switch (expanded, recursive) {
        case (true, false): expansion.collapse([id])
        case (true, true): expansion.collapseRecursively([id])
        case (false, false): expansion.expand([id])
        case (false, true): Task { await expansion.expandRecursively([id]) }
        }
    }

    /// The selected folder rows that can expand, in display order.
    private func selectedExpandableFolders(_ expansion: InlineExpansion) -> [FileItem] {
        tab.selection.selectedItems.filter { expansion.isExpandable($0) }
    }

    /// → and ⌥→ (VIEWS-G231): expands every selected folder (⌥: recursively). Returns `false`
    /// when no selected row can expand (→ then scrolls the columns like a plain table).
    @discardableResult
    func expandSelectedFolders(recursive: Bool, modifiers: CommandModifiers = []) -> Bool {
        guard let expansion = inlineExpansion else { return false }
        let folders = selectedExpandableFolders(expansion)
        if recursive {
            guard !folders.isEmpty else { return false }
            send(.viewExpandAllSubfolders, modifiers: modifiers) {
                await expansion.expandRecursively(folders.map(\.id))
            }
            return true
        }
        let collapsed = folders.filter { !expansion.isExpanded($0.id) }
        guard !collapsed.isEmpty else { return false }
        send(.viewExpandFolder, modifiers: modifiers) {
            expansion.expand(collapsed.map(\.id))
        }
        return true
    }

    /// ← and ⌥← (VIEWS-G231): collapses every selected expanded folder (⌥: with all its
    /// descendants); on a child row whose folder is not expanded the parent row is selected.
    /// Returns `false` when nothing applies (← then scrolls the columns).
    @discardableResult
    func collapseSelectedFolders(recursive: Bool, modifiers: CommandModifiers = []) -> Bool {
        guard let expansion = inlineExpansion else { return false }
        let folders = selectedExpandableFolders(expansion)
        let expanded = folders.filter { expansion.isExpanded($0.id) }
        if recursive {
            let ids = (expanded.isEmpty ? folders : expanded).map(\.id)
            guard !ids.isEmpty || expansion.hasExpandedRows else { return false }
            send(.viewCollapseAllFolders, modifiers: modifiers) { [weak self] in
                if ids.isEmpty { self?.tab.expandedFolders = [] } else { expansion.collapseRecursively(ids) }
            }
            return true
        }
        if !expanded.isEmpty {
            send(.viewCollapseFolder, modifiers: modifiers) {
                expansion.collapse(expanded.map(\.id))
            }
            return true
        }
        return selectInlineParent()
    }

    /// Selects the expanded folder row the focused child row belongs to (← on a child row whose
    /// folder is not expanded, VIEWS-G231).
    @discardableResult
    func selectInlineParent() -> Bool {
        guard let expansion = inlineExpansion, let focused = tab.selection.focusedID ?? tab.selection.selectedItems.first?.id,
              let parent = expansion.parent(of: focused), tab.contents.snapshot.contains(parent) || expansion.isSelectable(parent) else { return false }
        surface?.showsKeyboardFocus = true
        surface?.focusedGroupID = nil
        tab.selection.moveFocus(to: parent, selects: true)
        surface?.selectionDidChange()
        surface?.scroll(toVisible: .item(parent), position: .minimal)
        return true
    }
}
