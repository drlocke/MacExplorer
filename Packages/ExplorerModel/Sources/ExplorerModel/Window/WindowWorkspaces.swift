import ExplorerCore
import ExplorerStores
import Foundation

public extension WindowModel {
    /// The workspace the window shows, `nil` when it was never opened from one or it was deleted.
    var workspace: Workspace? { workspaceID.flatMap(app.stores.workspaces.workspace) }

    /// The window's tabs as a workspace: each tab with its folder and second folder, without
    /// history, selection and scroll position, and the view of every folder.
    func captureWorkspace(id: UUID = UUID(), name: String, symbolName: String = Workspace.symbolNames[0]) -> Workspace {
        var views: [Workspace.FolderView] = []
        for tab in allTabs {
            guard let view = tab.workspaceView, !views.contains(where: { $0.location.isSameLocation(as: view.location) }) else { continue }
            views.append(view)
        }
        return Workspace(id: id, name: name, symbolName: symbolName, tabs: tabs.map { $0.makeState().preparedForWorkspace() },
                         selectedIndex: activeIndex ?? 0, views: views)
    }

    /// Saves the window's tabs as a new workspace, named after the active folder. Its section in
    /// the navigation pane unfolds, so the new row can be seen and renamed (PANE-169).
    @discardableResult
    func saveWorkspace() -> Workspace? {
        guard let active = activeTab else { return nil }
        let store = app.stores.workspaces
        let base = active.titleInfo.baseTitle
        let names = Set(store.workspaces.map(\.name))
        var name = base, number = 2
        while names.contains(name) {
            name = "\(base) \(number)"
            number += 1
        }
        let workspace = captureWorkspace(name: name)
        store.save(workspace)
        app.setNavigationSection(.workspaces, expanded: true)
        workspaceID = workspace.id
        app.sessionDidChange()
        return workspace
    }

    /// Replaces the saved tabs of a workspace with the window's; name, symbol and place stay.
    func updateWorkspace(_ workspace: Workspace) {
        app.stores.workspaces.save(captureWorkspace(id: workspace.id, name: workspace.name, symbolName: workspace.symbolName))
        workspaceID = workspace.id
        app.sessionDidChange()
    }

    /// Shows a workspace in this window: its tabs take the place of the current ones. Tabs that
    /// are not part of the workspace being left can be reopened with ⇧⌘T.
    func openWorkspace(_ workspace: Workspace) {
        guard !workspace.tabs.isEmpty else { return }
        let left = tabs.map { $0.makeState() }
        if !left.isEmpty, !workspace.showsSameFolders(as: left), self.workspace?.showsSameFolders(as: left) != true {
            app.closedItems.push(.tabs(left, windowID: id, indices: Array(left.indices)))
        }
        // The navigation pane keeps what is expanded.
        let expansion = activeTab?.navigationPaneExpansion ?? []
        let replacements = workspace.tabs.map { state in
            let tab = TabModel(state: state.duplicated(), app: app)
            for side in tab.sides { side.navigationPaneExpansion = expansion }
            tab.adoptViews(of: workspace)
            return tab
        }
        workspaceID = workspace.id
        replaceTabs(with: replacements, selecting: workspace.selectedIndex)
        app.navigationAnnouncements.workspaceOpened(workspace.name, in: self)
    }
}

public extension AppModel {
    /// Shows a workspace in a new window.
    @discardableResult
    func openWorkspaceInNewWindow(_ workspace: Workspace) -> WindowModel? {
        guard !workspace.tabs.isEmpty else { return nil }
        let states = workspace.tabs.map { $0.duplicated() }
        let window = WindowModel(state: WindowState(tabs: states, selectedTabID: states[workspace.selectedIndex].id, workspaceID: workspace.id), app: self)
        for tab in window.tabs { tab.adoptViews(of: workspace) }
        register(window)
        onWindowActivationRequested?(window)
        return window
    }
}

extension TabState {
    /// The state a workspace keeps: the folders without history, selection and scroll position.
    nonisolated func preparedForWorkspace() -> TabState {
        var copy = preparedForRestore(restoreHistory: false)
        copy.history.updateCurrentViewState(NavigationHistory.ViewState())
        if var companion = copy.split?.companion {
            companion.history.updateCurrentViewState(NavigationHistory.ViewState())
            copy.split?.companion = companion
        }
        return copy
    }
}

extension TabModel {
    /// The view a workspace saves for this folder: the shown one, or the one a workspace asked
    /// for while the tab has not loaded yet.
    var workspaceView: Workspace.FolderView? {
        if let requestedView { return requestedView }
        guard hasStarted, resolvedView.context != nil else { return nil }
        return Workspace.FolderView(location: location, settings: viewSettings)
    }

    /// Shows both sides with the views of a workspace once they load.
    func adoptViews(of workspace: Workspace) {
        for side in sides { side.requestedView = workspace.view(for: side.location) }
    }

    /// Applies the requested view to a freshly resolved one and records it for the folder. The
    /// folder's type and its remembered expansion stay the folder's own.
    func applyingRequestedView(to resolved: ResolvedViewSettings, at target: Location) -> ResolvedViewSettings {
        guard let requested = requestedView else { return resolved }
        requestedView = nil
        guard requested.location.isSameLocation(as: target), resolved.context != nil else { return resolved }
        var result = resolved
        result.settings = requested.settings
        result.settings.template = resolved.settings.template
        result.settings.folderTypeSource = resolved.settings.folderTypeSource
        result.settings.expandedFolders = resolved.settings.expandedFolders
        if result.settings != resolved.settings { app.viewSettingsService.record(result.settings, for: result) }
        return result
    }
}
