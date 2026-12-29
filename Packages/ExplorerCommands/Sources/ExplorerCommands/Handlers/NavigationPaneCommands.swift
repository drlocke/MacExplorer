import ExplorerCore
import ExplorerModel
import ExplorerStores
import ExplorerSystem
import Foundation

/// The navigation pane commands (PANE-003 … PANE-037, PANE-021, A11Y-G043, MAC-G020, MAC-G030):
/// the root-node toggles, Expand to Open Folder, Expand to Current Folder (⇧⌘E), the node's
/// Expand / Collapse (recursive with ⌥), Move Up / Move Down of Quick access pins and of whole
/// sections (PANE-169), Restore Default Pinned Folders, Restore Default Section Order, Import Finder Sidebar Favorites…, Remove from Navigation Pane and
/// Navigation Pane Settings…. The tag rows' commands are ``TagCommands``.
///
/// The node a command acts on is, in this order: the payload `.string(<node id>)` the pane
/// sends for its keys, the clicked node of a context menu (its location or folder item), and
/// for the menu bar the row that shows the tab's location while the navigation pane is shown.
final class NavigationPaneCommands: CommandHandler {
    let environment: CommandEnvironment

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The setting behind each root-node toggle (PANE-017).
    static let paneToggles: [CommandID: SettingKey<Bool>] = [
        .navExpandToOpenFolder: AppSettings.Keys.navigationPaneExpandToOpenFolder,
        .navShowAllFolders: AppSettings.Keys.navigationPaneShowAllFolders,
        .navShowLibraries: AppSettings.Keys.navigationPaneShowLibraries,
        .navShowHome: AppSettings.Keys.navigationPaneShowHome,
        .navShowGallery: AppSettings.Keys.navigationPaneShowGallery,
        .navShowThisMac: AppSettings.Keys.navigationPaneShowThisMac,
        .navShowNetwork: AppSettings.Keys.navigationPaneShowNetwork,
        .navShowServers: AppSettings.Keys.navigationPaneShowServers,
        .navShowWorkspaces: AppSettings.Keys.navigationPaneShowWorkspaces,
        .navShowTags: AppSettings.Keys.navigationPaneShowTags,
        .navShowTrash: AppSettings.Keys.navigationPaneShowTrash,
    ]

    var commandIDs: [CommandID] {
        [.navMenu, .navExpandToCurrentFolder, .navSettings, .navExpand, .navCollapse, .navExpandAll, .navCollapseAll, .navMovePinUp,
         .navMovePinDown, .navMoveSectionUp, .navMoveSectionDown, .navResetSectionOrder, .navResetDefaultPins, .navImportFinderFavorites, .navRemoveFromNavigationPane]
            + Array(Self.paneToggles.keys).sorted()
    }

    // MARK: Validation

    func state(for command: CommandID, in context: CommandContext) -> CommandState {
        let app = context.app
        if let key = Self.paneToggles[command] { return .toggle(app.settings[key]) }
        switch command {
        case .navMenu:
            return .enabled
        case .navExpandToCurrentFolder:
            return .enabledIf(context.window != nil && context.tab != nil)
        case .navSettings:
            return .enabledIf(app.dialogs != nil)
        case .navExpand, .navCollapse, .navExpandAll, .navCollapseAll:
            guard let (tree, node) = Self.node(in: context) else { return .disabled }
            let expanded = tree.isExpanded(node.id)
            switch command {
            case .navExpand: return .enabledIf(node.isExpandable && !expanded)
            case .navCollapse: return .enabledIf(expanded)
            case .navExpandAll: return .enabledIf(node.isExpandable && node.folderURL != nil)
            default: return .enabledIf(expanded || tree.expandedIDs.contains { $0.hasPrefix(node.id + "/") })
            }
        case .navMovePinUp, .navMovePinDown:
            guard let pin = Self.pin(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            let store = app.stores.quickAccess
            return .enabledIf(command == .navMovePinUp ? store.canMoveUp(pin.id) : store.canMoveDown(pin.id))
        case .navMoveSectionUp, .navMoveSectionDown:
            guard let (tree, section) = Self.section(in: context) else { return context.surface == .contextMenu ? .hidden : .disabled }
            return .enabledIf(tree.canMoveSection(section, by: command == .navMoveSectionUp ? -1 : 1))
        case .navResetSectionOrder:
            return .enabledIf(app.canOrderNavigationSections && !app.navigationSectionOrder.isStandard)
        case .navResetDefaultPins:
            return .enabled
        case .navImportFinderFavorites:
            return .enabledIf(environment.tools != nil)
        case .navRemoveFromNavigationPane:
            return removalTarget(in: context) == nil ? (context.surface == .contextMenu ? .hidden : .disabled) : .enabled
        default:
            return .disabled
        }
    }

    // MARK: Performing

    func perform(_ command: CommandID, in context: CommandContext) async -> CommandResult {
        let app = context.app
        if let key = Self.paneToggles[command] {
            app.set(!app.settings[key], for: key)
            return .performed
        }
        switch command {
        case .navMenu:
            return .performed
        case .navExpandToCurrentFolder:
            return await expandToCurrentFolder(in: context)
        case .navSettings:
            app.dialogs?.showSettings(tab: .navigation)
        case .navExpand:
            guard let (tree, node) = Self.node(in: context) else { return .unavailable }
            tree.expand(node.id)
        case .navCollapse:
            guard let (tree, node) = Self.node(in: context) else { return .unavailable }
            tree.collapse(node.id)
        case .navExpandAll:
            guard let (tree, node) = Self.node(in: context) else { return .unavailable }
            return await expandRecursively(node.id, in: tree, context: context)
        case .navCollapseAll:
            guard let (tree, node) = Self.node(in: context) else { return .unavailable }
            tree.collapseAll(below: node.id)
        case .navMovePinUp, .navMovePinDown:
            return movePin(up: command == .navMovePinUp, in: context)
        case .navMoveSectionUp, .navMoveSectionDown:
            return moveSection(up: command == .navMoveSectionUp, in: context)
        case .navResetSectionOrder:
            app.stores.settings.reset(AppSettings.Keys.navigationPaneSectionOrder)
        case .navResetDefaultPins:
            _ = await app.stores.quickAccess.restoreDefaultPins()
        case .navImportFinderFavorites:
            return await importFinderFavorites(in: context)
        case .navRemoveFromNavigationPane:
            switch removalTarget(in: context) {
            case .tag(let name)?: app.stores.tags.setShowInSidebar(false, for: name)
            case .library(let id)?: app.stores.libraries.setShowInNavigationPane(false, for: id)
            case nil: return .unavailable
            }
        default:
            return .unhandled
        }
        return .performed
    }

    // MARK: Nodes

    /// The tree and node a command acts on (see the type's documentation). The tree is only
    /// read while the navigation pane is shown (it is created by the pane).
    static func node(in context: CommandContext) -> (NavigationTreeModel, NavigationNode)? {
        guard let window = context.window, context.app.settings[AppSettings.Keys.uiNavigationPaneVisible] else { return nil }
        let tree = window.navigationTree
        if case .string(let id)? = context.payload, let node = tree.node(id) { return (tree, node) }
        if let location = clickedNodeLocation(in: context) {
            guard let id = tree.visibleNodeID(for: location), let node = tree.node(id) else { return nil }
            return (tree, node)
        }
        guard context.surface == .menuBar || context.surface == .keyboard, let tab = context.tab,
              let id = tree.visibleNodeID(for: tab.location), let node = tree.node(id) else { return nil }
        return (tree, node)
    }

    /// The location of the clicked node: its own location, else the folder of its item.
    static func clickedNodeLocation(in context: CommandContext) -> Location? {
        if let location = context.clickedLocation { return location }
        if let item = context.clickedItem, item.isFolderLike, !VirtualItems.isVirtual(item) { return .folder(at: item.url) }
        return nil
    }

    /// The Quick access pin a Move Up / Move Down acts on: the clicked pin, else (menu bar) the
    /// pin of the tab's folder.
    static func pin(in context: CommandContext) -> QuickAccessPin? {
        let store = context.app.stores.quickAccess
        if case .string(let id)? = context.payload, let window = context.window,
           let pinID = window.navigationTree.node(id)?.pinID, let index = store.index(of: pinID) {
            return store.pins[index]
        }
        if let location = clickedNodeLocation(in: context) {
            if let url = location.folderURL { return store.pin(for: url) }
            return store.pin(for: location)
        }
        guard context.targetKind == nil, let tab = context.tab else { return nil }
        if let url = tab.folderURL { return store.pin(for: url) }
        return store.pin(for: tab.location)
    }

    private enum RemovalTarget {
        case tag(String)
        case library(LibraryID)
    }

    /// Remove from Navigation Pane: a tag row or a library row (MAC-G020, CMD-287).
    private func removalTarget(in context: CommandContext) -> RemovalTarget? {
        switch context.clickedLocation {
        case .tag(let tag)?:
            return context.app.stores.tags.entry(named: tag.name)?.showInSidebar == true ? .tag(tag.name) : nil
        case .library(let id)?:
            return context.app.stores.libraries.library(id)?.showInNavigationPane == true ? .library(id) : nil
        default:
            return nil
        }
    }

    // MARK: Expand to Current Folder (PANE-021)

    /// ⇧⌘E: reveals and selects the current folder's row, expands it one level and gives the
    /// tree the focus; a hidden pane is shown first. The chrome selects and scrolls the row
    /// itself (`ChromeControlling.revealInNavigationPane`); a chrome that cannot (no pane, no
    /// such row) leaves it to the model's tree, which reveals the row for the next pane.
    private func expandToCurrentFolder(in context: CommandContext) async -> CommandResult {
        let app = context.app
        guard let window = context.window, let tab = context.tab else { return .unavailable }
        if !app.settings[AppSettings.Keys.uiNavigationPaneVisible] {
            app.set(true, for: AppSettings.Keys.uiNavigationPaneVisible)
            await app.settle(AppSettings.Keys.uiNavigationPaneVisible, at: true)
        }
        if let chrome = window.chrome, await chrome.revealInNavigationPane(Self.revealTarget(of: tab), expandsTarget: true, focuses: true) {
            return .performed
        }
        let tree = window.navigationTree
        guard let id = await tree.reveal(Self.revealTarget(of: tab)) else {
            window.chrome?.focus(.navigationPane)
            return .performed
        }
        if let node = tree.node(id), node.isExpandable { await tree.expandAndWait(id) }
        window.chrome?.focus(.navigationPane)
        return .performed
    }

    /// The location ⇧⌘E reveals: the searched location of a search, else the tab's.
    static func revealTarget(of tab: TabModel) -> Location {
        if case .search(let request) = tab.location { return request.scope }
        return tab.location
    }

    // MARK: Recursive expansion (PANE-023)

    /// Expands below a node; at the row limit asks whether to continue.
    private func expandRecursively(_ id: String, in tree: NavigationTreeModel, context: CommandContext) async -> CommandResult {
        while let result = await tree.expandRecursively(id), result.reachedLimit, !result.wasCancelled {
            guard let dialogs = context.app.dialogs else { break }
            let request = AlertRequest(message: CommandTexts.continueExpandingQuestion, informativeText: result.limitMessage,
                                       buttons: [AlertButton(id: "continue", title: CommandTexts.continueExpandingButton, role: .default), .cancel])
            guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "continue" else { return .cancelled }
        }
        return .performed
    }

    // MARK: Pins (PANE-028, A11Y-G043)

    private func movePin(up: Bool, in context: CommandContext) -> CommandResult {
        let app = context.app
        let store = app.stores.quickAccess
        guard let pin = Self.pin(in: context) else { return .unavailable }
        let moved = up ? store.moveUp(pin.id) : store.moveDown(pin.id)
        guard let index = moved else { return .unavailable }
        let name = Self.pinName(pin, app: app)
        app.announcements.announce(Announcement(category: .navigation, key: "pin", text: CommandTexts.itemMoved(name, position: index + 1, of: store.pins.count),
                                                priority: .medium, scope: context.window.map { .window($0.id) } ?? .global))
        return .performed
    }

    /// The display name of a pin.
    static func pinName(_ pin: QuickAccessPin, app: AppModel) -> String {
        switch pin.target {
        case .location(let location):
            return app.titles.info(for: location, cachedTitle: nil).baseTitle
        case .folder(let bookmark), .savedSearch(let bookmark):
            let url = URL(filePath: bookmark.path, directoryHint: .isDirectory)
            return app.displayName(ofFolder: url)
        }
    }

    // MARK: Sections (PANE-169, A11Y-G043)

    /// The section whose heading the pane names in the payload.
    static func section(in context: CommandContext) -> (NavigationTreeModel, NavigationSection)? {
        guard case .string? = context.payload, let (tree, node) = node(in: context), case .heading(let section) = node.kind else { return nil }
        return (tree, section)
    }

    private func moveSection(up: Bool, in context: CommandContext) -> CommandResult {
        guard let (tree, section) = Self.section(in: context), let position = tree.moveSection(section, by: up ? -1 : 1) else { return .unavailable }
        let text = CommandTexts.itemMoved(section.title, position: position.index + 1, of: position.count)
        context.app.announcements.announce(Announcement(category: .navigation, key: "section", text: text, priority: .medium,
                                                        scope: context.window.map { .window($0.id) } ?? .global))
        return .performed
    }

    // MARK: Finder favorites (MAC-G030)

    /// Import Finder Sidebar Favorites… (MAC-G030, MAC-G031): a checklist of Finder's favourites
    /// that are not pinned yet (Finder order and names, all checked), the Locations rows that map
    /// to navigation-pane settings (preset to Finder's state) and the Connect to Server
    /// favourites and recents ("Server favorites (2)"); the checked rows are pinned, shown and
    /// imported without duplicates. From onboarding (`.dialog`) a sidebar that cannot be read or
    /// offers nothing new is skipped silently (logged); from the menus it is reported.
    private func importFinderFavorites(in context: CommandContext) async -> CommandResult {
        let app = context.app
        let isOnboarding = context.surface == .dialog
        guard let tools = environment.tools else { return .unavailable }
        guard let sidebar = await tools.finderSidebarImport() else {
            Log.system.notice("Finder's sidebar could not be read for the import")
            if !isOnboarding { context.report(CommandTexts.finderFavoritesUnavailable, error: true) }
            return .performed
        }
        let offer = await FinderImportOffer(sidebar: sidebar, app: app)
        guard !offer.isEmpty else {
            Log.system.info("Finder's sidebar offers nothing new to import")
            if !isOnboarding { context.report(CommandTexts.finderFavoritesNothingNew) }
            return .performed
        }
        let chosen: Set<String>
        let answer = await environment.panels?.chooseChecklist(offer.checklist(isOnboarding: isOnboarding, home: app.homeDirectory), anchor: context.dialogAnchor) ?? .unsupported
        switch answer {
        case .chosen(let ids):
            chosen = ids
        case .cancelled:
            return .cancelled
        case .unsupported:
            // Without the checklist sheet: the new favourites after a confirmation that names them.
            guard !offer.favorites.isEmpty else { return .unavailable }
            if let dialogs = app.dialogs {
                let names = offer.favorites.map { "• " + $0.name }.joined(separator: "\n")
                let request = AlertRequest(message: CommandTexts.importFinderFavoritesQuestion(offer.favorites.count), informativeText: names,
                                           buttons: [AlertButton(id: "import", title: CommandTexts.importButton, role: .default), .cancel])
                guard await dialogs.showAlert(request, anchor: context.dialogAnchor).buttonID == "import" else { return .cancelled }
            }
            chosen = Set(offer.favorites.indices.map(FinderImportOffer.favoriteID))
        }
        let pinned = await offer.apply(chosen, app: app)
        context.report(pinned > 0 ? CommandTexts.finderFavoritesImported(pinned) : CommandTexts.finderSidebarImported)
        return .performed
    }
}
