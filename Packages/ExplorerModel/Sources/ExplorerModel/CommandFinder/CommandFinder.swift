import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation

/// What choosing an entry of Find Command or Folder… does (PAL-004, PAL-005).
public nonisolated enum CommandFinderAction: Hashable, Sendable {
    /// Runs a command, for an item of a filled menu with its payload.
    case command(CommandID, payload: CommandPayload?)
    /// Opens a location in the active tab.
    case folder(Location)
    /// Opens a file with its app, or a saved search in the active tab.
    case file(URL)
    /// Shows an open tab, in whichever window it is.
    case tab(UUID)
    /// Shows a workspace.
    case workspace(UUID)
    /// Connects to a server over its default way in.
    case server(UUID)
    /// Shows a setting.
    case setting(SettingsDestination)
    /// Opens a typed path or address.
    case address(String)
    /// Hands the text to the search.
    case search(String)

    /// Whether the entry can open in a new tab (⌘↩).
    public var opensInNewTab: Bool {
        switch self {
        case .folder, .address: true
        default: false
        }
    }
}

/// An item of a menu that is filled when it opens (a template, an app, a column), as the app's
/// command handlers list it.
public nonisolated struct CommandFinderMenuItem: Hashable, Sendable {
    /// The command and its payload.
    public var command: CommandID
    public var payload: CommandPayload?
    /// The title.
    public var title: String
    /// The icon; `nil` = the command's symbol.
    public var icon: CommandFinderEntry.Icon?

    /// An item.
    public init(command: CommandID, payload: CommandPayload?, title: String, icon: CommandFinderEntry.Icon? = nil) {
        self.command = command
        self.payload = payload
        self.title = title
        self.icon = icon
    }
}

/// A completion of a typed path (the address bar's suggestions).
public nonisolated struct CommandFinderAddress: Hashable, Sendable {
    /// The name.
    public var title: String
    /// The path, or what ↩ does.
    public var detail: String
    /// The text the completion stands for.
    public var text: String
    /// The icon.
    public var icon: CommandFinderEntry.Icon

    /// A completion.
    public init(title: String, detail: String, text: String, icon: CommandFinderEntry.Icon) {
        self.title = title
        self.detail = detail
        self.text = text
        self.icon = icon
    }
}

/// The entries of Find Command or Folder… that all windows share (PAL-002).
///
/// Commands and settings change only with the language and the key preset, so they are prepared
/// once; everything else is read from the models when the panel opens. Pins, recent folders,
/// favorites and saved searches are resolved off the main actor: the panel shows those of the last
/// time at once and the current ones a moment later.
public final class CommandFinder {
    /// An entry with what it does.
    struct Item {
        var entry: CommandFinderEntry
        var action: CommandFinderAction
    }

    /// The prepared commands of the menu bar.
    nonisolated struct Commands: Sendable {
        struct Key: Hashable, Sendable {
            var preset: KeyBindingPreset
            var language: String?
        }

        var key: Key
        var commands: [CommandFinderCatalog.MenuCommand]
        var lists: [CommandFinderCatalog.DynamicList]

        static func make(_ key: Key) -> Commands {
            let menuBar = CommandFinderCatalog.menuBar(preset: key.preset)
            return Commands(key: key, commands: menuBar.commands, lists: menuBar.lists)
        }
    }

    /// The items of a filled menu; the app connects it to the menus' own provider.
    public var menuItems: ((CommandFinderCatalog.DynamicList, CommandContext) async -> [CommandFinderMenuItem])?

    private unowned let app: AppModel
    private var preparedCommands: Commands?
    private var preparedSettings: (language: String?, items: [Item])?
    /// The resolved folders, favorites and saved searches of the last time.
    private var resolvedItems: [Item] = []

    init(app: AppModel) {
        self.app = app
    }

    /// Prepares the commands in the background, so that the panel opens without a delay. The app
    /// calls it once after launch.
    public func prepare() {
        let key = commandsKey
        guard preparedCommands?.key != key else { return }
        Task { [weak self] in
            let commands = await Task.detached(priority: .utility) { Commands.make(key) }.value
            guard let self, self.preparedCommands?.key != key else { return }
            self.preparedCommands = commands
        }
    }

    /// Forgets what was kept from the history (Clear MacExplorer History).
    func forgetHistory() {
        resolvedItems = []
    }

    private var commandsKey: Commands.Key {
        Commands.Key(preset: app.settings[AppSettings.Keys.keyboardPreset], language: LocalizationOverride.effectiveLanguage)
    }

    /// The commands of the menu bar.
    var commands: Commands {
        let key = commandsKey
        if let preparedCommands, preparedCommands.key == key { return preparedCommands }
        let commands = Commands.make(key)
        preparedCommands = commands
        return commands
    }

    /// The settings of the Settings window.
    func settingItems() -> [Item] {
        let language = LocalizationOverride.effectiveLanguage
        if let preparedSettings, preparedSettings.language == language { return preparedSettings.items }
        guard let dialogs = app.dialogs else { return [] }
        let items = dialogs.settingsDestinations().map { destination in
            Item(entry: CommandFinderEntry(id: .init(.setting, destination.id), title: destination.title, detail: destination.path,
                                           icon: .symbol(destination.symbolName), otherTitles: destination.otherTitles, keywords: destination.keywords),
                 action: .setting(destination))
        }
        preparedSettings = (language, items)
        return items
    }

    // MARK: Folders, tabs and workspaces

    /// Everything the models know without looking at the disk: the folders of the Go menu, the
    /// drives, cloud storage, tags, open tabs, workspaces and servers.
    func immediateItems(in context: CommandContext) -> [Item] {
        standardFolders() + drives() + tags() + openTabs(excluding: context.tab) + workspaces() + servers()
    }

    /// The pins, frequent and recent folders, favorites and saved searches of the last time.
    var lastResolvedItems: [Item] { resolvedItems }

    /// The current pins, frequent and recent folders, favorites and saved searches.
    func resolveItems() async -> [Item] {
        let stores = app.stores
        async let pins = stores.quickAccess.resolvedPins()
        async let frequent = stores.recentItems.frequentFolders(limit: Self.folderLimit)
        async let recent = stores.recentItems.recentFolders()
        async let favorites = stores.favorites.resolvedFavorites()
        async let searches = stores.savedSearches.savedSearchFiles()
        let names = app.breadcrumbContext
        var items: [Item] = []
        for pin in await pins where pin.isAvailable {
            switch pin.pin.target {
            case .folder:
                guard let url = pin.url else { continue }
                items.append(folder(.folderLocation(url), title: pin.displayName ?? names.displayName(ofFolder: url.modelPath), names: names))
            case .location(let location):
                items.append(folder(location, title: app.titles.info(for: location, cachedTitle: nil).baseTitle, names: names))
            case .savedSearch:
                guard let url = pin.url else { continue }
                items.append(savedSearch(url))
            }
        }
        for url in await frequent.map(\.url) + recent.map(\.url) {
            items.append(folder(.folderLocation(url), title: names.displayName(ofFolder: url.modelPath), names: names))
        }
        for favorite in await favorites where favorite.status == .available {
            let name = FileNameCodec.display(fromPOSIX: favorite.url.lastPathComponent)
            items.append(Item(entry: CommandFinderEntry(id: .init(.favorite, favorite.url.modelPath), title: name,
                                                        detail: names.presentedPath(favorite.url.deletingLastPathComponent().modelPath), icon: .file(favorite.url)),
                              action: .file(favorite.url)))
        }
        items += await searches.map(savedSearch)
        resolvedItems = items
        return items
    }

    /// The most frequent folders that are listed.
    private static let folderLimit = 50

    private func folder(_ location: Location, title: String, command: CommandID? = nil, otherTitles: [String] = [], keywords: [String] = [],
                        names: BreadcrumbModel.Context) -> Item {
        let detail = location.folderURL.map { names.presentedPath($0.modelPath) } ?? ""
        return Item(entry: CommandFinderEntry(id: .init(.folder, location.identityKey), title: title, detail: detail, icon: .location(location), command: command,
                                              otherTitles: otherTitles, keywords: keywords),
                    action: .folder(location))
    }

    private func savedSearch(_ url: URL) -> Item {
        let name = FileNameCodec.display(fromPOSIX: url.deletingPathExtension().lastPathComponent)
        return Item(entry: CommandFinderEntry(id: .init(.savedSearch, url.modelPath), title: name, icon: .symbol("magnifyingglass")), action: .file(url))
    }

    /// The location of each folder command of the Go menu.
    func location(of command: CommandID) -> Location? {
        let folders = app.specialFolders
        return switch command {
        case .goHome: .home
        case .goGallery: .gallery
        case .goThisMac: .thisMac
        case .goNetwork: .network
        case .goLibraries: .libraries
        case .goTrash: .trash
        case .goHomeFolder: folders.location(for: .home)
        case .goDesktop: folders.location(for: .desktop)
        case .goDocuments: folders.location(for: .documents)
        case .goDownloads: folders.location(for: .downloads)
        case .goPictures: folders.location(for: .pictures)
        case .goMusic: folders.location(for: .music)
        case .goMovies: folders.location(for: .movies)
        case .goApplications: folders.location(for: .applications)
        case .goUtilities: folders.location(for: .utilities)
        case .goLibrary: folders.location(for: .library)
        case .goICloudDrive: app.providedFolders()[.iCloudDrive].map(Location.folderLocation)
        default: nil
        }
    }

    private func standardFolders() -> [Item] {
        let names = app.breadcrumbContext
        return CommandFinderCatalog.folderCommands.compactMap { command in
            guard let location = location(of: command) else { return nil }
            return folder(location, title: CommandCatalog.title(of: command), command: command, otherTitles: CommandFinderCatalog.titles(of: command),
                          keywords: CommandFinderCatalog.keywords(for: command), names: names)
        }
    }

    private func drives() -> [Item] {
        let names = app.breadcrumbContext
        let keywords = CommandFinderCatalog.driveKeywords
        let volumes = app.volumes.volumes.map { volume in
            folder(.folderLocation(volume.mountPoint), title: volume.name, keywords: keywords, names: names)
        }
        let cloud = app.cloudRoots.map { root in
            folder(.folderLocation(URL(filePath: root.path, directoryHint: .isDirectory)), title: root.name, names: names)
        }
        return volumes + cloud
    }

    private func tags() -> [Item] {
        let path = CommandCatalog.title(of: .goTags)
        return app.stores.tags.tagRefs.map { tag in
            let location = Location.tag(tag)
            return Item(entry: CommandFinderEntry(id: .init(.folder, location.identityKey), title: tag.name, detail: path, icon: .location(location)),
                        action: .folder(location))
        }
    }

    private func openTabs(excluding current: TabModel?) -> [Item] {
        app.windows.flatMap { window in
            window.tabs.filter { $0.focusedSide !== current }.map { tab in
                let info = tab.focusedSide.titleInfo
                return Item(entry: CommandFinderEntry(id: .init(.tab, tab.id.uuidString), title: info.baseTitle,
                                                      detail: info.toolTip == info.baseTitle ? "" : info.toolTip, icon: .location(tab.focusedSide.location)),
                            action: .tab(tab.id))
            }
        }
    }

    private func servers() -> [Item] {
        app.servers.list.serversInOrder.map { server in
            let group = server.groupID.flatMap { app.servers.list.group($0)?.name }
            return Item(entry: CommandFinderEntry(id: .init(.server, server.id.uuidString), title: server.name,
                                                  detail: [group, server.address].compactMap { $0 }.joined(separator: " – "),
                                                  icon: .symbol(server.system.symbolName)),
                        action: .server(server.id))
        }
    }

    private func workspaces() -> [Item] {
        app.stores.workspaces.workspaces.map { workspace in
            Item(entry: CommandFinderEntry(id: .init(.workspace, workspace.id.uuidString), title: workspace.name, icon: .symbol(workspace.symbolName)),
                 action: .workspace(workspace.id))
        }
    }
}
