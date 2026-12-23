import Foundation

/// The commands Find Command or Folder… offers (PAL-002, PAL-004): those of the menu bar with the
/// menu they are in, found by every title they have in English and German and by the words
/// people know them by from Windows or the Finder.
///
/// Menus themselves are left out, their items are listed. Of the lists that are filled when a menu
/// opens, ``dynamicSources`` are listed too.
public enum CommandFinderCatalog {
    /// A command of the menu bar.
    public struct MenuCommand: Hashable, Sendable {
        /// The command.
        public let command: CommandID
        /// The title the menu asks for.
        public let title: CommandDescriptor.TitleSelection?
        /// The menu whose title the entry's title starts with ("Sort By: Size").
        public let prefix: CommandID?
        /// The conditions of the item and of the menus around it; the command is left out while
        /// one of them is false, like its menu item.
        public let conditions: [MenuLayout.Condition]
        /// The entry.
        public let entry: CommandFinderEntry
    }

    /// A list of a menu whose items are listed as entries.
    public struct DynamicList: Hashable, Sendable {
        /// The command that holds the list.
        public let command: CommandID
        /// The source of the items.
        public let source: MenuLayout.DynamicSource
        /// The menu whose title the items' titles start with ("Open With: Preview").
        public let prefix: CommandID?
        /// The menu path including the list's own menu ("File ▸ New").
        public let path: String
        /// The conditions of the list and of the menus around it.
        public let conditions: [MenuLayout.Condition]
    }

    /// The lists whose items make sense outside their menu: templates, apps, the further columns
    /// to sort, group and show, kinds to filter and custom actions. Folders and tags are entries of
    /// their own; destinations of Move To and Copy To stay out, because "Downloads" is a folder to
    /// open and not a place to move something to.
    public static let dynamicSources: Set<MenuLayout.DynamicSource> = [
        .templates, .openWithApps, .sortColumns, .groupColumns, .columns, .kindFilters, .folderTypes, .quickActions, .customActions,
    ]

    /// Commands of the menu bar that are not listed: the finder itself, the nine numbered tabs and
    /// workspaces (listed by name) and the seven tag buttons, which have no name of their own.
    public static let excludedCommands: Set<CommandID> = [
        .goFindCommandOrFolder,
        .tabSelect1, .tabSelect2, .tabSelect3, .tabSelect4, .tabSelect5, .tabSelect6, .tabSelect7, .tabSelect8, .tabSelect9,
        .workspaceSelect1, .workspaceSelect2, .workspaceSelect3, .workspaceSelect4, .workspaceSelect5,
        .workspaceSelect6, .workspaceSelect7, .workspaceSelect8, .workspaceSelect9,
        .fileToggleFavoriteTag1, .fileToggleFavoriteTag2, .fileToggleFavoriteTag3, .fileToggleFavoriteTag4,
        .fileToggleFavoriteTag5, .fileToggleFavoriteTag6, .fileToggleFavoriteTag7,
    ]

    /// The Go menu's folders: listed as folders, with their path and their shortcut.
    public static let folderCommands: [CommandID] = [
        .goHome, .goGallery, .goThisMac, .goNetwork, .goLibraries, .goTrash, .goHomeFolder, .goDesktop, .goDocuments, .goDownloads,
        .goPictures, .goMusic, .goMovies, .goApplications, .goUtilities, .goLibrary, .goICloudDrive, .goRecents,
    ]

    /// The menus whose items say too little on their own: "Size" is listed as "Sort By: Size".
    public static let prefixingMenus: Set<CommandID> = [
        .fileNewMenu, .fileOpenWith, .archiveCompressToMenu, .shareSendToMenu, .shareGiveAccessMenu, .searchScopeMenu, .searchAdvancedMenu,
        .viewTextSizeMenu, .sortMenu, .groupMenu, .viewFilterMenu, .columnMenu, .viewShowMenu, .navMenu, .viewOptimizeFolderFor,
        .networkMenu, .serverMenu, .driveMenu, .driveDiskImageMenu, .toolsLibrariesMenu,
    ]

    /// The title of an item with the title of its menu in front, unless it names the menu itself.
    public static func title(_ title: String, prefix menu: CommandID?) -> String {
        guard let menu, let name = CommandCatalog.descriptor(for: menu)?.title, !title.localizedCaseInsensitiveContains(name) else { return title }
        return loc("commandFinder.title.inMenu \(name) \(title)")
    }

    /// The separator of a menu path.
    public static let pathSeparator = " ▸ "

    /// The commands and lists of the menu bar for a key preset, each command once (where it comes
    /// first), in menu order.
    public static func menuBar(preset: KeyBindingPreset) -> (commands: [MenuCommand], lists: [DynamicList]) {
        var commands: [MenuCommand] = []
        var lists: [DynamicList] = []
        var seen = excludedCommands.union(folderCommands)
        /// Where the walk is: the menu titles, the conditions so far and the menu that explains its items.
        struct Place {
            var path: [String]
            var conditions: [MenuLayout.Condition] = []
            var prefix: CommandID?

            func adding(_ condition: MenuLayout.Condition?) -> Place {
                var place = self
                if let condition { place.conditions.append(condition) }
                return place
            }
        }
        func add(_ command: CommandID, title: CommandDescriptor.TitleSelection?, at place: Place) {
            guard let descriptor = CommandCatalog.descriptor(for: command), descriptor.isProvided,
                  descriptor.kind == .action || descriptor.kind == .toggle, seen.insert(descriptor.id).inserted else { return }
            let entry = entry(for: descriptor, title: descriptor.title(for: title ?? .standard), prefix: place.prefix,
                              detail: place.path.joined(separator: pathSeparator))
            commands.append(MenuCommand(command: descriptor.id, title: title, prefix: place.prefix, conditions: place.conditions, entry: entry))
        }
        func walk(_ elements: [MenuLayout.Element], parent: MenuLayout.Item?, at place: Place) {
            for element in elements {
                switch element {
                case .separator, .system:
                    continue
                case .dynamic(let source):
                    guard let parent, dynamicSources.contains(source) else { continue }
                    lists.append(DynamicList(command: parent.command, source: source, prefix: place.prefix,
                                             path: place.path.joined(separator: pathSeparator), conditions: place.conditions))
                case .item(let item):
                    var inner = place.adding(item.condition)
                    add(item.command, title: item.title, at: inner)
                    if let alternate = item.alternate { add(alternate.command, title: nil, at: inner.adding(alternate.condition)) }
                    guard !item.children.isEmpty else { continue }
                    if item.presentation == .submenu {
                        inner.path.append(CommandCatalog.descriptor(for: item.command)?.title(for: item.title ?? .standard) ?? item.command.rawValue)
                        inner.prefix = prefixingMenus.contains(item.command) ? item.command : nil
                    }
                    walk(item.children, parent: item, at: inner)
                }
            }
        }
        for menu in MenuLayout.menuBar where !menu.isHiddenByDefault {
            walk(MenuLayout.resolved(menu.elements, for: preset), parent: nil, at: Place(path: [menu.title]))
        }
        return (commands, lists)
    }

    /// The entry of a command: found by its titles in both languages, with and without the menu in
    /// front, and by its keywords.
    public static func entry(for descriptor: CommandDescriptor, title: String, prefix: CommandID? = nil, detail: String) -> CommandFinderEntry {
        CommandFinderEntry(id: .init(.command, descriptor.id.rawValue), title: Self.title(title, prefix: prefix), detail: detail,
                           icon: .symbol(descriptor.symbolName), command: descriptor.id, otherTitles: titles(of: descriptor, prefix: prefix),
                           keywords: keywords(for: descriptor.id))
    }

    /// The titles of a menu item that is not a catalog command (an app, a template, a column) in
    /// every language: only the menu in front of the name differs.
    public static func titles(of name: String, prefix: CommandID?) -> [String] {
        languages.map { language in LocalizationOverride.withLanguage(language) { title(name, prefix: prefix) } } + [name]
    }

    /// The languages every name is found in, whatever language the app shows.
    public static let languages = ["en", "de"]

    /// Every title of a command in every language.
    static func titles(of descriptor: CommandDescriptor, prefix: CommandID? = nil) -> [String] {
        let variants = descriptor.titleVariants.filter { $0 != .commandBarLeading && $0 != .rightToLeft }
        return languages.flatMap { language in
            LocalizationOverride.withLanguage(language) {
                variants.flatMap { variant in
                    let own = descriptor.title(variant)
                    return prefix == nil ? [own] : [title(own, prefix: prefix), own]
                }
            }
        }
    }

    /// The titles of a command in every language (folders of the Go menu).
    public static func titles(of command: CommandID) -> [String] {
        CommandCatalog.descriptor(for: command).map { titles(of: $0) } ?? []
    }

    /// The words a command is known by besides its titles, in every language.
    public static func keywords(for command: CommandID) -> [String] {
        keywordKeys[command].map(keywords(forKey:)) ?? []
    }

    /// The words every drive is known by.
    public static var driveKeywords: [String] { keywords(forKey: locKey("commandFinder.keywords.drive")) }

    private static func keywords(forKey key: String) -> [String] {
        languages.flatMap { language in
            LocalizationOverride.withLanguage(language) { locDynamic(key) }.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }

    /// The String Catalog keys of the keywords: comma-separated words from Windows and the Finder.
    static let keywordKeys: [CommandID: String] = [
        .appSettings: locKey("commandFinder.keywords.settings"),
        .appMakeDefaultFileBrowser: locKey("commandFinder.keywords.defaultFileBrowser"),
        .archiveCompressToZip: locKey("commandFinder.keywords.compress"),
        .archiveExtractAll: locKey("commandFinder.keywords.extract"),
        .cloudFreeUpSpace: locKey("commandFinder.keywords.freeUpSpace"),
        .cloudFreeUpSpaceInCloud: locKey("commandFinder.keywords.freeUpSpace"),
        .compareSelection: locKey("commandFinder.keywords.compare"),
        .driveEject: locKey("commandFinder.keywords.eject"),
        .driveFormat: locKey("commandFinder.keywords.format"),
        .editCopyAsPath: locKey("commandFinder.keywords.copyPath"),
        .editUndo: locKey("commandFinder.keywords.undo"),
        .fileBatchRename: locKey("commandFinder.keywords.batchRename"),
        .fileCreateAlias: locKey("commandFinder.keywords.alias"),
        .fileDeletePermanently: locKey("commandFinder.keywords.deletePermanently"),
        .fileMoveToTrash: locKey("commandFinder.keywords.moveToTrash"),
        .fileNewFolder: locKey("commandFinder.keywords.newFolder"),
        .fileNewTextDocument: locKey("commandFinder.keywords.newTextDocument"),
        .fileProperties: locKey("commandFinder.keywords.properties"),
        .fileQuickLook: locKey("commandFinder.keywords.quickLook"),
        .fileRename: locKey("commandFinder.keywords.rename"),
        .fileRestorePreviousVersions: locKey("commandFinder.keywords.previousVersions"),
        .goApplications: locKey("commandFinder.keywords.applications"),
        .goGoToFolder: locKey("commandFinder.keywords.goToFolder"),
        .goHomeFolder: locKey("commandFinder.keywords.homeFolder"),
        .goThisMac: locKey("commandFinder.keywords.thisMac"),
        .goTrash: locKey("commandFinder.keywords.trash"),
        .networkConnectToServer: locKey("commandFinder.keywords.connectToServer"),
        .networkMapNetworkDrive: locKey("commandFinder.keywords.mapNetworkDrive"),
        .selectAll: locKey("commandFinder.keywords.selectAll"),
        .toolsAnalyzeDiskSpace: locKey("commandFinder.keywords.diskSpace"),
        .toolsClearHistory: locKey("commandFinder.keywords.clearHistory"),
        .toolsOpenInTerminal: locKey("commandFinder.keywords.terminal"),
        .toolsUninstallApp: locKey("commandFinder.keywords.uninstallApp"),
        .trashEmpty: locKey("commandFinder.keywords.emptyTrash"),
        .viewHiddenItems: locKey("commandFinder.keywords.hiddenItems"),
        .viewRefresh: locKey("commandFinder.keywords.refresh"),
        .viewTextBigger: locKey("commandFinder.keywords.textSize"),
        .viewTwoFolders: locKey("commandFinder.keywords.twoFolders"),
        .serverNew: locKey("commandFinder.keywords.newServer"),
        .serverShowAll: locKey("commandFinder.keywords.allServers"),
        .workspaceSaveTabs: locKey("commandFinder.keywords.saveTabs"),
    ]

    /// The commands suggested in the empty field while items are selected, best first.
    public static let selectionSuggestions: [CommandID] = [
        .fileOpen, .fileRename, .editCopyAsPath, .fileProperties, .archiveExtractAll, .archiveCompressToZip, .fileQuickLook, .fileDuplicate, .fileMoveToTrash,
    ]

    /// The commands suggested in the empty field without a selection, best first.
    public static let folderSuggestions: [CommandID] = [
        .editPaste, .fileNewFolder, .tabNew, .viewTwoFolders, .toolsOpenInTerminal, .viewHiddenItems, .toolsAnalyzeDiskSpace, .appSettings,
    ]
}
