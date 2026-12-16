import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The Dock menu (TAB-051, Appendix A §4 Dock menu, D-56): Pinned Folders ▸ (at most 12),
/// Frequent Folders ▸ (at most 10, absent while `privacy.showFrequentFolders` is off), New
/// Window, New Tab, Gather Windows and Close All Windows; macOS appends the window list,
/// Options, Show All Windows, Hide and Quit.
///
/// The Dock asks for the menu synchronously and shows a snapshot, so the folder lists come from a
/// cache that ``refresh()`` updates (at launch, on activation and after every request). A folder
/// chosen from the Dock opens through the external-open routing (TAB-034); New Tab without a
/// window opens a window.
final class DockMenuBuilder: NSObject {
    /// The most pinned folders listed.
    static let pinnedLimit = 12
    /// The most frequent folders listed.
    static let frequentLimit = 10

    private weak var app: AppModel?
    private let target: MenuCommandTarget
    private let provider: DynamicMenuProvider
    private var pinned: [CommandMenuEntry] = []
    private var frequent: [CommandMenuEntry] = []
    private var refreshTask: Task<Void, Never>?

    /// A builder over the app's command lists.
    init(app: AppModel, provider: DynamicMenuProvider) {
        self.app = app
        self.provider = provider
        target = MenuCommandTarget(app: app, surface: .dockMenu)
        super.init()
    }

    /// Recomputes the cached folder lists.
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard let app else { return nil }
        refreshTask?.cancel()
        let context = app.dispatcher.context(for: nil, surface: .dockMenu)
        let provider = provider
        let task = Task { [weak self] in
            let pins = await provider.contents(for: .pinnedFolders, parent: .goPinnedFolders, context: context)
            let frequent = await provider.contents(for: .frequentFolders, parent: .goFrequentFolders, context: context)
            guard !Task.isCancelled, let self else { return }
            self.pinned = Self.entries(of: pins).prefix(Self.pinnedLimit).map { $0 }
            self.frequent = Self.entries(of: frequent).prefix(Self.frequentLimit).map { $0 }
        }
        refreshTask = task
        return task
    }

    private static func entries(of contents: [DynamicMenuContent]) -> [CommandMenuEntry] {
        contents.compactMap { content in
            if case .entry(let entry) = content, entry.kind == .item { return entry }
            return nil
        }
    }

    /// The Dock menu now.
    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false
        defer { refresh() }
        guard let app else { return menu }
        for element in MenuLayout.dockMenu {
            switch element {
            case .separator:
                if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
            case .item(let item):
                if let entry = makeItem(item, app: app) { menu.addItem(entry) }
            case .dynamic, .system:
                break
            }
        }
        while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        return menu
    }

    private func makeItem(_ item: MenuLayout.Item, app: AppModel) -> NSMenuItem? {
        let context = app.dispatcher.context(for: nil, surface: .dockMenu)
        let state = app.dispatcher.state(of: item.command, in: context)
        guard !state.isHidden else { return nil }
        let title = app.dispatcher.title(of: item.command, selection: item.title, state: state, context: context)
        let menuItem = NSMenuItem(title: title, action: #selector(performItem(_:)), keyEquivalent: "")
        menuItem.target = self
        menuItem.representedObject = MenuItemCommand(command: item.command, layoutTitle: item.title)
        menuItem.identifier = NSUserInterfaceItemIdentifier("dock.\(item.command.rawValue)")
        switch item.command {
        case .goFrequentFolders:
            guard app.settings[AppSettings.Keys.privacyShowFrequentFolders] else { return nil }
            menuItem.submenu = folderMenu(title: title, entries: frequent)
            menuItem.isEnabled = !frequent.isEmpty
        case .goPinnedFolders:
            menuItem.submenu = folderMenu(title: title, entries: pinned)
            menuItem.isEnabled = !pinned.isEmpty
        case .windowGatherWindows, .windowCloseAll:
            menuItem.isEnabled = !app.windows.isEmpty
        case .fileNewWindow, .tabNew:
            menuItem.isEnabled = true
        default:
            menuItem.isEnabled = state.isEnabled
        }
        return menuItem
    }

    private func folderMenu(title: String, entries: [CommandMenuEntry]) -> NSMenu {
        let menu = NSMenu(title: title)
        menu.autoenablesItems = false
        for entry in entries {
            let item = NSMenuItem(title: entry.title, action: #selector(performItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = DynamicEntryCommand(entry: entry, command: entry.command ?? .goPinnedFolders)
            item.isEnabled = entry.isEnabled
            item.toolTip = entry.toolTip
            if let url = entry.iconURL { item.setVisibleImage(DynamicMenuProvider.placeholderIcon(isFolder: true, url: url)) }
            menu.addItem(item)
        }
        return menu
    }

    // MARK: Performing

    @objc func performItem(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? MenuItemCommand else { return }
        _ = perform(command)
    }

    /// Performs a Dock menu choice (tests call it with the item's command).
    @discardableResult
    func perform(_ command: MenuItemCommand) -> Task<Void, Never>? {
        guard let app else { return nil }
        let router = app.openRouter
        switch (command.command, command.payload) {
        case (.goPinnedFolders, .url(let url)?), (.goFrequentFolders, .url(let url)?):
            return Task { _ = await router.route(.folders([url])) }
        case (.goPinnedFolders, .location(let location)?), (.goFrequentFolders, .location(let location)?):
            return Task { _ = await router.route(.locations([location])) }
        case (.tabNew, _) where app.windows.isEmpty:
            return Task { _ = await router.route(.reopen) }
        default:
            guard let task = target.perform(command.command, payload: command.payload) else { return nil }
            return Task { _ = await task.value }
        }
    }
}
