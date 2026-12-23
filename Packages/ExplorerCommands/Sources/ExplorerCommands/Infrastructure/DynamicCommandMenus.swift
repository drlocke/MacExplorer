import ExplorerCore
import ExplorerModel
import ExplorerOperations
import ExplorerStores
import Foundation

/// One entry of a dynamic list (Appendix A §4 `⟨dynamic⟩`): a command with a payload, a
/// separator or a section header. The app turns entries into menu items; performing an item
/// runs ``command`` through the dispatcher with ``payload`` in the context.
public struct CommandMenuEntry: Hashable, Sendable {
    /// What the entry is.
    public enum Kind: String, Hashable, Sendable {
        /// A menu item that performs ``CommandMenuEntry/command``.
        case item
        /// A separator.
        case separator
        /// A section header (not selectable).
        case header
    }

    /// The ⌥ alternate of an entry ("Remove from List" on frequent folders).
    public struct Alternate: Hashable, Sendable {
        /// The title shown while ⌥ is held.
        public var title: String
        /// The command performed with ``payload``, or with the entry's payload when it is `nil`.
        public var command: CommandID
        /// The payload of the alternate when it differs from the entry's (Remove “<connector>”
        /// under Search Again In, SRCH-094); menus perform `command` with
        /// `alternate.payload ?? entry.payload`.
        public var payload: CommandPayload?

        /// An alternate.
        public init(title: String, command: CommandID, payload: CommandPayload? = nil) {
            self.title = title
            self.command = command
            self.payload = payload
        }
    }

    /// Item, separator or header.
    public var kind: Kind
    /// The command the item performs (`nil` for separators and headers).
    public var command: CommandID?
    /// The title.
    public var title: String
    /// The payload handed to the command.
    public var payload: CommandPayload?
    /// The check mark.
    public var check: CommandCheckState
    /// Whether the item can be chosen.
    public var isEnabled: Bool
    /// Bold (the default app of Open With).
    public var isDefault: Bool
    /// The tooltip (the path of a folder, the history entry's location).
    public var toolTip: String?
    /// An SF Symbol for the item.
    public var symbolName: String?
    /// A file or app whose icon the item shows.
    public var iconURL: URL?
    /// The colour index (1–7) of a tag entry.
    public var tagColorIndex: Int?
    /// The ⌥ alternate.
    public var alternate: Alternate?

    /// An item.
    public init(command: CommandID, title: String, payload: CommandPayload? = nil, check: CommandCheckState = .off, isEnabled: Bool = true,
                isDefault: Bool = false, toolTip: String? = nil, symbolName: String? = nil, iconURL: URL? = nil, tagColorIndex: Int? = nil,
                alternate: Alternate? = nil) {
        kind = .item
        self.command = command
        self.title = title
        self.payload = payload
        self.check = check
        self.isEnabled = isEnabled
        self.isDefault = isDefault
        self.toolTip = toolTip
        self.symbolName = symbolName
        self.iconURL = iconURL
        self.tagColorIndex = tagColorIndex
        self.alternate = alternate
    }

    private init(kind: Kind, title: String) {
        self.kind = kind
        command = nil
        self.title = title
        payload = nil
        check = .off
        isEnabled = false
        isDefault = false
    }

    /// A separator.
    public static let separator = CommandMenuEntry(kind: .separator, title: "")

    /// A section header.
    public static func header(_ title: String) -> CommandMenuEntry { CommandMenuEntry(kind: .header, title: title) }
}

/// Computes the entries of the dynamic lists whose commands this package implements (history,
/// recent, frequent and pinned folders, cloud storage, tags, Sort By / Group By columns, the
/// column list, Move To / Copy To and Extract To destinations, templates, Open With, recent
/// searches, kind filters and folder types). Entries are built when their submenu opens; the
/// file system and Launch Services are only asked off the main actor through the services.
public final class DynamicCommandMenus {
    let environment: CommandEnvironment

    /// The number of recent destinations listed (A11Y-G042).
    public static let recentDestinationLimit = 5
    /// The number of frequent folders listed.
    public static let frequentFolderLimit = 10
    /// The kinds of the Filter ▾ menu (D-14).
    public static let filterKinds: [KindMap.Kind] = [.document, .picture, .video, .music, .folder, .program]
    /// The folder types of Optimize Folder For (VIEW-071).
    public static let folderTypes: [FolderType] = [.generalItems, .documents, .pictures, .music, .videos]

    init(environment: CommandEnvironment) {
        self.environment = environment
    }

    /// The sources this provider fills (every source except the system's Services, Continuity
    /// Camera and Share menus, which the menus build from AppKit).
    public static let supportedSources: Set<MenuLayout.DynamicSource> = Set<MenuLayout.DynamicSource>([
        .history, .recentFolders, .frequentFolders, .pinnedFolders, .cloudProviders, .tags, .sortColumns, .groupColumns, .columns,
        .destinations, .extractDestinations, .templates, .openWithApps, .recentSearches, .kindFilters, .folderTypes, .workspaceSymbols, .serverWays,
        .comparisonTabs,
    ]).union(areaSources)

    /// The entries of a dynamic source; `parent` is the command that holds the list (it decides
    /// between Copy To and Move To, and Open With and Always Open With).
    public func entries(for source: MenuLayout.DynamicSource, parent: CommandID, in context: CommandContext) async -> [CommandMenuEntry] {
        switch source {
        case .history: historyEntries(in: context)
        case .recentFolders: await recentFolderEntries(in: context)
        case .frequentFolders: await frequentFolderEntries(in: context)
        case .pinnedFolders: await pinnedFolderEntries(in: context)
        case .cloudProviders: cloudEntries(in: context)
        case .tags: tagEntries(in: context)
        case .sortColumns: columnKeyEntries(sorting: true, in: context)
        case .groupColumns: columnKeyEntries(sorting: false, in: context)
        case .columns: columnToggleEntries(in: context)
        case .destinations: await destinationEntries(moving: parent == .editMoveTo || parent == .editMoveToFolder, in: context)
        case .extractDestinations: await extractDestinationEntries(in: context)
        case .templates: await templateEntries(in: context)
        case .openWithApps: await openWithEntries(always: parent == .fileAlwaysOpenWith, in: context)
        case .recentSearches: recentSearchEntries(in: context)
        case .kindFilters: kindFilterEntries(in: context)
        case .folderTypes: folderTypeEntries(in: context)
        case .workspaceSymbols: workspaceSymbolEntries(in: context)
        case .serverWays: serverWayEntries(in: context)
        case .comparisonTabs: comparisonTabEntries(in: context)
        default: await areaEntries(for: source, parent: parent, in: context)
        }
    }

    // MARK: Navigation

    private func historyEntries(in context: CommandContext) -> [CommandMenuEntry] {
        guard let tab = context.tab else { return [] }
        let breadcrumbs = context.app.breadcrumbContext
        return tab.history.historyMenuEntries { NavigationHistory.defaultMenuText(for: $0, context: breadcrumbs) }.map { entry in
            CommandMenuEntry(command: .goHistory, title: entry.title, payload: .historyEntry(entry.id), check: entry.isCurrent ? .on : .off,
                             toolTip: entry.toolTip, symbolName: entry.location.symbolName)
        }
    }

    private func folderEntry(_ command: CommandID, url: URL, app: AppModel, alternate: CommandMenuEntry.Alternate? = nil) -> CommandMenuEntry {
        CommandMenuEntry(command: command, title: app.displayName(ofFolder: url), payload: .url(url), toolTip: url.commandPath, iconURL: url,
                         alternate: alternate)
    }

    private func recentFolderEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        let folders = await app.stores.recentItems.recentFolders()
        var entries = folders.map { folderEntry(.goRecentFolders, url: $0.url, app: app) }
        if !entries.isEmpty { entries.append(.separator) }
        entries.append(CommandMenuEntry(command: .goClearRecentFolders, title: CommandCatalog.title(of: .goClearRecentFolders), isEnabled: !folders.isEmpty))
        return entries
    }

    private func frequentFolderEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        let alternate = CommandMenuEntry.Alternate(title: MenuLayout.removeFromListTitle, command: .fileRemoveFromQuickAccess)
        return await app.stores.recentItems.frequentFolders(limit: Self.frequentFolderLimit).map {
            folderEntry(.goFrequentFolders, url: $0.url, app: app, alternate: alternate)
        }
    }

    private func pinnedFolderEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        return await app.stores.quickAccess.resolvedPins().compactMap { pin in
            switch pin.pin.target {
            case .location(let location):
                let title = app.titles.info(for: location, cachedTitle: nil).baseTitle
                return CommandMenuEntry(command: .goPinnedFolders, title: title, payload: .location(location), symbolName: location.symbolName)
            case .folder, .savedSearch:
                guard let url = pin.url else { return nil }
                var entry = folderEntry(.goPinnedFolders, url: url, app: app)
                if let name = pin.displayName { entry.title = name }
                entry.isEnabled = pin.isAvailable
                return entry
            }
        }
    }

    private func cloudEntries(in context: CommandContext) -> [CommandMenuEntry] {
        context.app.cloudRoots.map { root in
            let url = URL(filePath: root.path, directoryHint: .isDirectory)
            return CommandMenuEntry(command: .goCloudStorage, title: root.name, payload: .url(url), toolTip: root.path, iconURL: url)
        }
    }

    private func tagEntries(in context: CommandContext) -> [CommandMenuEntry] {
        context.app.stores.tags.tagRefs.map { tag in
            CommandMenuEntry(command: .goTags, title: tag.name, payload: .tag(tag), tagColorIndex: tag.color == .none ? nil : tag.color.rawValue)
        }
    }

    // MARK: Views

    private func columnKeyEntries(sorting: Bool, in context: CommandContext) -> [CommandMenuEntry] {
        guard let tab = context.tab else { return [] }
        if context.location == .gallery {
            // PANE-062: the Gallery sorts by its own four orders; it has no groups of its own.
            guard sorting else { return [] }
            let current = context.app.gallery.sort
            return ArrangementCommands.galleryOrders.map { order in
                CommandMenuEntry(command: .sortByColumn, title: ArrangementCommands.title(of: order), payload: .string(order.rawValue),
                                 check: current == order ? .on : .off)
            }
        }
        let settings = tab.viewSettings
        let visible = settings.layout == .details ? settings.columns.map(\.key)
            : PropertyCatalog.defaultView(for: PropertyCatalog.ViewTemplate(folderType: settings.folderType)).columnKeys
        let fixed = Set(sorting ? ArrangementCommands.sortKeys.values : ArrangementCommands.groupKeys.values)
        let keys = (sorting ? PropertyCatalog.sortByKeys(visibleColumns: visible) : PropertyCatalog.groupByKeys(visibleColumns: visible))
            .filter { !fixed.contains($0) }
        return keys.map { key in
            let checked = sorting ? settings.sort.first?.key == key : settings.groupBy == key
            return CommandMenuEntry(command: sorting ? .sortByColumn : .groupByColumn, title: PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue,
                                    payload: .property(key), check: checked ? .on : .off)
        }
    }

    private func columnToggleEntries(in context: CommandContext) -> [CommandMenuEntry] {
        guard let tab = context.tab else { return [] }
        let settings = tab.viewSettings
        let current = settings.columns.map(\.key)
        // The Git and cloud columns are offered where they apply (DEV-125, C.0.5), like the
        // header's own menu.
        let keys = PropertyCatalog.headerMenuColumns(for: PropertyCatalog.ViewTemplate(folderType: settings.folderType), currentColumns: current,
                                                     context: tab.propertyLocationContext)
        return keys.map { key in
            CommandMenuEntry(command: .columnToggle, title: PropertyCatalog.descriptor(for: key)?.title ?? key.rawValue, payload: .property(key),
                             check: current.contains(key) ? .on : .off, isEnabled: key != .name)
        }
    }

    private func kindFilterEntries(in context: CommandContext) -> [CommandMenuEntry] {
        guard let tab = context.tab else { return [] }
        let active = tab.contents.settings.kindFilter
        var entries = Self.filterKinds.map { kind in
            CommandMenuEntry(command: .viewFilterMenu, title: kind.label, payload: .string(kind.rawValue), check: active.contains(kind) ? .on : .off)
        }
        entries.append(.separator)
        entries.append(CommandMenuEntry(command: .viewClearFilters, title: CommandCatalog.title(of: .viewClearFilters), isEnabled: tab.contents.settings.isFiltered))
        return entries
    }

    private func folderTypeEntries(in context: CommandContext) -> [CommandMenuEntry] {
        guard let tab = context.tab else { return [] }
        let current = tab.resolvedView.settings.folderType
        return Self.folderTypes.map { type in
            CommandMenuEntry(command: .viewOptimizeFolderFor, title: type.title, payload: .string(type.rawValue), check: type == current ? .on : .off)
        }
    }

    // MARK: Destinations (OPS-017, OPS-018, OPS-019, A11Y-G042)

    /// Move To / Copy To: the other tabs' folders, the pinned folders, the five most recent
    /// destinations and the standard folders (MenuLayout `.destinations`), each once; then the
    /// Choose Location item. Moving into the items' own folder is disabled.
    private func destinationEntries(moving: Bool, in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        let command: CommandID = moving ? .editMoveTo : .editCopyTo
        var urls: [URL] = []
        var enabled: [String: Bool] = [:]
        func add(_ url: URL, isEnabled: Bool = true) {
            let path = url.commandPath
            guard enabled[path] == nil else { return }
            enabled[path] = isEnabled
            urls.append(url)
        }
        for tab in app.allTabs where tab !== context.tab {
            if let folder = tab.folderURL { add(folder) }
        }
        for pin in await app.stores.quickAccess.resolvedPins() where pin.isAvailable {
            if case .folder = pin.pin.target, let url = pin.url { add(url) }
        }
        for destination in await app.stores.recentDestinations.destinations().prefix(Self.recentDestinationLimit) {
            add(destination.url, isEnabled: destination.isEnabled)
        }
        for name in ["Desktop", "Documents", "Downloads", "Music", "Pictures", "Movies"] {
            add(app.homeDirectory.appending(component: name, directoryHint: .isDirectory)) // posix-name: standard home folder
        }
        let sourceFolders = Set(context.fileItems.map { $0.url.parentFolder.commandPath })
        var entries = urls.map { url in
            var entry = folderEntry(command, url: url, app: app)
            let isOwnFolder = moving && sourceFolders == [url.commandPath]
            entry.isEnabled = (enabled[url.commandPath] ?? true) && !isOwnFolder
            return entry
        }
        entries.append(.separator)
        let choose: CommandID = moving ? .editMoveToFolder : .editCopyToFolder
        entries.append(CommandMenuEntry(command: choose, title: CommandCatalog.title(of: choose)))
        return entries
    }

    /// Extract To ▸: Desktop, Documents, Downloads, the recent destinations, then Choose Folder….
    private func extractDestinationEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        let app = context.app
        var urls = ["Desktop", "Documents", "Downloads"].map { app.homeDirectory.appending(component: $0, directoryHint: .isDirectory) } // posix-name: standard home folders
        for destination in await app.stores.recentDestinations.destinations() where destination.destination.operation == .extractTo {
            if !urls.contains(where: { $0.commandPath == destination.url.commandPath }) { urls.append(destination.url) }
        }
        var entries = urls.map { folderEntry(.archiveExtractToMenu, url: $0, app: app) }
        entries.append(.separator)
        entries.append(CommandMenuEntry(command: .archiveExtractToMenu, title: MenuLayout.chooseFolderTitle, payload: .string(ArchiveCommands.chooseFolderPayload)))
        return entries
    }

    // MARK: Items

    /// New ▸ (OPS-096): the templates without a fixed New ▸ item (Markdown, the Office documents,
    /// the user's templates) in menu order, each running `file.newFromTemplate` with its
    /// identifier. The menu merges them alphabetically with the fixed items (Windows ShellNew order).
    private func templateEntries(in context: CommandContext) async -> [CommandMenuEntry] {
        guard let provider = environment.templates, let templates = try? await provider.templates() else { return [] }
        let isEnabled = context.newItemFolder != nil
        return templates.filter { $0.commandID == .fileNewFromTemplate }.map { template in
            var iconURL: URL?
            if case .user(let url) = template.source { iconURL = url }
            return CommandMenuEntry(command: .fileNewFromTemplate, title: template.menuTitle, payload: .string(template.id), isEnabled: isEnabled,
                                    symbolName: CommandCatalog.descriptor(for: .fileNewFromTemplate)?.symbolName, iconURL: iconURL)
        }
    }

    /// Open With ▸ (CMD-201, DEV-185): the default app first, then the others; App Store… and
    /// Choose Another App…. *Always Open With* checks the per-file default.
    private func openWithEntries(always: Bool, in context: CommandContext) async -> [CommandMenuEntry] {
        let files = context.fileItems.filter { !$0.isFolderLike && $0.archivePath == nil }.map(\.url)
        guard !files.isEmpty, files.count == context.items.count else { return [] }
        let command: CommandID = always ? .fileAlwaysOpenWith : .fileOpenWith
        let list = await context.app.services.applications.openWithList(for: files)
        var entries = list.entries.map { entry in
            CommandMenuEntry(command: command, title: entry.title, payload: .url(entry.application.url),
                             check: always && entry.isPerFileDefault ? .on : .off, isDefault: entry.isDefault, iconURL: entry.application.url)
        }
        if !entries.isEmpty { entries.append(.separator) }
        entries.append(CommandMenuEntry(command: .fileFindAppInAppStore, title: CommandCatalog.title(of: .fileFindAppInAppStore),
                                        isEnabled: list.appStoreSearchURL != nil))
        entries.append(CommandMenuEntry(command: .fileChooseAnotherApp, title: CommandCatalog.title(of: .fileChooseAnotherApp)))
        return entries
    }

    /// Recent Searches ▸ (SRCH-079): the ten most recent, then Clear Search History; with
    /// `privacy.saveSearchHistory` off one disabled "No Recent Searches".
    private func recentSearchEntries(in context: CommandContext) -> [CommandMenuEntry] {
        let app = context.app
        guard app.settings[AppSettings.Keys.privacySaveSearchHistory] else {
            return [CommandMenuEntry(command: .searchRecentSearches, title: CommandTexts.noRecentSearches, isEnabled: false)]
        }
        var entries = app.stores.searchHistory.recentEntries(limit: 10).map { entry in
            CommandMenuEntry(command: .searchRecentSearches, title: entry.query, payload: .string(entry.query), symbolName: "clock")
        }
        if entries.isEmpty { entries.append(CommandMenuEntry(command: .searchRecentSearches, title: CommandTexts.noRecentSearches, isEnabled: false)) }
        entries.append(.separator)
        entries.append(CommandMenuEntry(command: .searchClearHistory, title: CommandCatalog.title(of: .searchClearHistory),
                                        isEnabled: !app.stores.searchHistory.storedEntries.isEmpty))
        return entries
    }
}
