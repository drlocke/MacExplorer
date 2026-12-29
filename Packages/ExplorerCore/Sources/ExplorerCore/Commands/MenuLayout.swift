import Foundation

/// The declarative structure of MacExplorer's menus: the menu bar and the Dock menu (Appendix A
/// §4), plus the element model shared by ``ContextMenuLayout`` and ``CommandBarLayout``.
///
/// Every item is a ``CommandID``; titles, symbols and shortcuts come from ``CommandCatalog`` and
/// the effective bindings, enablement and check states from the command handlers. Items that do
/// not apply are disabled, not hidden, except items with a ``Condition`` (the type-specific
/// groups marked *(shown when …)* in the appendix), which are hidden while the condition is false.
/// `MainMenuBuilder` (app target) and `ContextMenuBuilder` (ExplorerDesign) turn the elements
/// into `NSMenu`s.
public enum MenuLayout {
    // MARK: Element model

    /// One entry of a menu.
    public indirect enum Element: Hashable, Sendable {
        /// A command item (possibly a submenu or an inline dynamic list).
        case item(Item)
        /// A separator.
        case separator
        /// The place where the items of a dynamic source appear at run time.
        case dynamic(DynamicSource)
        /// Items that macOS provides (Services, window tiling, the Help search field …).
        case system(SystemContent)
    }

    /// How an item is presented.
    public enum Presentation: String, Hashable, Sendable, CaseIterable {
        /// A normal menu item.
        case plain
        /// A submenu; its content is ``Item/children``.
        case submenu
        /// The item expands in place into its ``Item/children`` (dynamic lists such as column names).
        case inline
        /// A row of small buttons (the Tags colour row, ``Item/children`` are its buttons).
        case palette
    }

    /// A command item.
    public struct Item: Hashable, Sendable {
        /// The command the item performs.
        public var command: CommandID
        /// The title the surface asks for; `nil` = the standard title (or the handler's override).
        public var title: CommandDescriptor.TitleSelection?
        /// The item is hidden while the condition is false.
        public var condition: Condition?
        /// The `[⌥]` alternate that replaces this item while ⌥ is held.
        public var alternate: Alternate?
        /// How the item and its children are shown.
        public var presentation: Presentation
        /// The children of a submenu, inline or palette item.
        public var children: [Element]
        /// The default verb, shown in bold (context menus).
        public var isDefault: Bool
        /// The item is added by AppKit itself (View ▸ Enter Full Screen); the builder only keeps
        /// the position and must not add a second item.
        public var isSystemProvided: Bool

        /// An item; the defaults are a plain item with the standard title.
        public init(
            _ command: CommandID,
            title: CommandDescriptor.TitleSelection? = nil,
            condition: Condition? = nil,
            alternate: Alternate? = nil,
            presentation: Presentation = .plain,
            children: [Element] = [],
            isDefault: Bool = false,
            isSystemProvided: Bool = false
        ) {
            self.command = command
            self.title = title
            self.condition = condition
            self.alternate = alternate
            self.presentation = presentation
            self.children = children
            self.isDefault = isDefault
            self.isSystemProvided = isSystemProvided
        }

        /// The dynamic sources directly inside this item.
        public var dynamicSources: [DynamicSource] {
            children.compactMap { if case .dynamic(let source) = $0 { source } else { nil } }
        }
    }

    /// An Option alternate (`NSMenuItem.isAlternate`): it replaces the preceding item while ⌥ is
    /// held and shares its key character with the modifier mask plus ⌥.
    public struct Alternate: Hashable, Sendable {
        /// The command shown while ⌥ is held.
        public var command: CommandID
        /// The presets in which the relation holds. In the other presets the alternate is a normal
        /// item directly below its base (`file.quickLookFullScreen` is an alternate only in the
        /// Finder preset, `edit.copyAsPathUnquoted` only in the Windows preset).
        public var presets: Set<KeyBindingPreset>
        /// The alternate exists only while the condition holds.
        public var condition: Condition?
        /// Base and alternate are presented without key equivalents so that AppKit can pair
        /// them although their bindings differ (`drive.eject` / `drive.ejectForWindows`,
        /// Appendix A open issue 10).
        public var suppressesKeyEquivalents: Bool

        /// An alternate that holds in every preset by default.
        public init(_ command: CommandID, presets: Set<KeyBindingPreset> = Set(KeyBindingPreset.allCases), condition: Condition? = nil, suppressesKeyEquivalents: Bool = false) {
            self.command = command
            self.presets = presets
            self.condition = condition
            self.suppressesKeyEquivalents = suppressesKeyEquivalents
        }
    }

    /// Content that macOS adds itself.
    public enum SystemContent: String, Hashable, Sendable, CaseIterable {
        /// Edit menu: AutoFill ▸, Start Dictation…, Emoji & Symbols.
        case editMenuAdditions
        /// Window menu: Fill, Center, Move & Resize ▸, Full Screen Tile ▸, Remove Window from Set.
        case windowTiling
        /// Help menu: the search field (`NSApp.helpMenu`).
        case helpSearchField
        /// Dock menu: window list, Options, Show All Windows, Hide, Quit.
        case dockAdditions
        /// Text fields: Cut, Copy, Paste, Select All (the address field's edit-mode menu).
        case textEditing
    }

    /// The run-time sources of dynamic lists.
    public enum DynamicSource: String, Hashable, Sendable, CaseIterable {
        /// The system Services menu (`NSApp.servicesMenu`).
        case systemServices
        /// Installed-app and user templates, merged alphabetically with the fixed New items (Windows ShellNew order).
        case templates
        /// The system Continuity Camera items ("Import from iPhone or iPad").
        case continuityCamera
        /// The apps for the selection: the default app first as "%@ (default)", then alphabetical.
        case openWithApps
        /// The libraries (Include in Library).
        case libraries
        /// Extraction destinations: Desktop, Documents, Downloads, recent destinations, then "Choose Folder…".
        case extractDestinations
        /// The ZIP filename encodings (CP437 … UTF-8, checkmark = current).
        case filenameEncodings
        /// The sharing services (`NSSharingServicePicker.standardShareMenuItem`).
        case shareServices
        /// Removable, ejectable and network volumes (Send To).
        case sendToVolumes
        /// The entries of the Send To folder; with ⌥ held also the home subfolders.
        case sendToEntries
        /// Move To / Copy To destinations: other tabs' folders, pinned folders, recent destinations, standard folders.
        case destinations
        /// Search Again In scopes (D-58).
        case searchAgainInScopes
        /// Date periods (Today … Last year).
        case datePeriods
        /// The Windows kind list mapped to UTTypes.
        case kinds
        /// The size buckets of Appendix C §C.3.2.
        case sizeBuckets
        /// Other searchable properties.
        case otherProperties
        /// The search history.
        case recentSearches
        /// The other visible columns of the current view (Sort By).
        case sortColumns
        /// The other visible groupable columns (Group By).
        case groupColumns
        /// Kind filters with checkmarks (Filter ▾).
        case kindFilters
        /// The columns of the folder template (Name disabled).
        case columns
        /// The buckets of one column (column filter).
        case columnFilterBuckets
        /// The tag colours.
        case tagColors
        /// The symbols of a workspace.
        case workspaceSymbols
        /// The ways into a server, the default first (SRV-003).
        case serverWays
        /// The other tabs with a folder to compare with (CMP-011).
        case comparisonTabs
        /// The command bar label modes (``CommandBarLayout/LabelMode``).
        case commandBarLabelModes
        /// The folder types (General items, Documents, Pictures, Music, Videos).
        case folderTypes
        /// Gallery collections: All Collections, source folders.
        case galleryCollections
        /// Library arrangements (Folder, Month, Day, Rating, Tag, Author, Album, Artist, Genre).
        case libraryArrangements
        /// The tags.
        case tags
        /// File Provider domains (OneDrive, Dropbox, Google Drive …).
        case cloudProviders
        /// Quick access pins.
        case pinnedFolders
        /// Top frequent folders; ⌥ on an item = "Remove from List".
        case frequentFolders
        /// Recent folders.
        case recentFolders
        /// The back/forward list of the active tab, current entry checked.
        case history
        /// The member folders of a library, checkmark = save location.
        case libraryMembers
        /// The library types (General items, Documents, Music, Pictures, Videos).
        case libraryTypes
        /// The custom actions.
        case customActions
        /// Shortcuts Quick Actions and Automator workflows, then the custom actions.
        case quickActions
        /// The system window list (`NSApp.windowsMenu`).
        case windowList

        /// True when the source's items are sorted together with the fixed items of their group.
        public var mergesWithSiblings: Bool { self == .templates }
    }

    // MARK: Conditions

    /// A fact about the selection, the clicked target or the environment that a ``Condition`` tests.
    public enum Fact: String, Hashable, Sendable, CaseIterable {
        /// The type of the target or of any selected item.
        case image, audioOrVideo, font, script, package
        /// Facts that hold for every one of several targets.
        case allImages, allFolders, allFiles, allFilesShareAnApp
        /// Item states: partial copies, ZIP name encoding, blocked previews and configured editors.
        case partialCopy, finderPartialCopy, nonUTF8ZipArchive, previewBlocked, editorConfigured
        /// Item states: cloud items and applications.
        case cloudItem, iCloud, universalAppOnAppleSilicon, inApplicationsFolder
        /// Item states: aliases, search results and favorite tags.
        case brokenAlias, aliasTargetIsFolder, aliasTargetIsFile, searchResult, favoriteTag
        /// The pasteboard and the undo history.
        case pasteboardHasFiles, pasteboardHasTextOrImage, canUndo, canRedo
        /// Optional system features in the environment.
        case appleIntelligenceAvailable, aiEligibleType, bluetoothFileExchangeInstalled, continuityCameraAvailable
        /// Optional commands and hardware enabled by settings or the environment.
        case extraExtractCommands, burnerPresent, photosCleanUpAvailable
        /// Volume properties.
        case bootVolume, volumeRenamable, supportsEncryption, encrypted, locked, hasDCIM, optical
        /// Volume properties: disk images, file systems and saved server passwords.
        case mountedDiskImage, fatOrExFAT, passwordSaved, smb
        /// The device is an iPhone or iPad (its app documents are reached through Finder, DEV-029).
        case mobileDevice
        /// The services a network host offers and its connection state.
        case offersScreenSharing, offersRemoteDesktop, offersSSH, offersWebpage, connected
        /// View states of the clicked node, breadcrumb segment or Trash.
        case nodeExpanded, currentSegment, trashGroupedByVolume
        /// The clicked row of the navigation pane is the heading of a section (PANE-169).
        case sectionHeading
        /// The selection groups of the command bar.
        case hasSelection, hostSelected, mountedShareSelected, archiveSelected, diskImagesSelected, ejectableVolumesSelected
        /// The active folder lies in iCloud Drive, or in another File Provider domain (OneDrive,
        /// Dropbox …): the command bar's "…" menu offers iCloud Settings… or Open <Provider> (DEV-072).
        case inICloudDrive, inCloudProviderDomain
        /// The active tab shows two folders, and the folder beside the active one is the leading side
        /// (TAB-083).
        case twoFolders, otherSideIsLeading
        /// One folder or drive is selected that the disk space analysis can measure (DEV-206).
        case driveSelected
    }

    /// The kind of the active location (derived from ``Location``).
    public enum LocationKind: String, Hashable, Sendable, CaseIterable {
        /// Folders (union folders included) and the virtual locations.
        case folder, home, thisMac, network, networkHost, trash, libraries, library, gallery, searchResults
        /// Archives, tag views and devices.
        case archive, tagView, allTags, device
        /// A disk space analysis (DEV-206).
        case storage
        /// Two compared folders or files.
        case comparison
        /// A group of servers, or all of them (SRV-004).
        case servers

        /// The kind of a location (union folders count as folders).
        public init(_ location: Location) {
            switch location {
            case .folder, .special: self = .folder
            case .home: self = .home
            case .thisMac: self = .thisMac
            case .network: self = .network
            case .networkHost: self = .networkHost
            case .trash: self = .trash
            case .libraries: self = .libraries
            case .library: self = .library
            case .gallery: self = .gallery
            case .search: self = .searchResults
            case .archive: self = .archive
            case .tag: self = .tagView
            case .allTags: self = .allTags
            case .device: self = .device
            case .storage: self = .storage
            case .comparison: self = .comparison
            case .servers: self = .servers
            }
        }
    }

    /// A visibility condition.
    public indirect enum Condition: Hashable, Sendable {
        /// The fact is known.
        case fact(Fact)
        /// The inner condition is false.
        case not(Condition)
        /// Every condition holds.
        case all([Condition])
        /// At least one condition holds.
        case any([Condition])
        /// The key binding preset is active.
        case preset(KeyBindingPreset)
        /// The active location is of this kind.
        case location(LocationKind)
    }

    /// The facts a surface knows when it evaluates conditions.
    public struct Context: Hashable, Sendable {
        /// The facts that hold.
        public var facts: Set<Fact>
        /// The active key binding preset.
        public var preset: KeyBindingPreset
        /// The kind of the active location, `nil` when unknown.
        public var location: LocationKind?

        /// A context.
        public init(facts: Set<Fact> = [], preset: KeyBindingPreset = .windows, location: LocationKind? = nil) {
            self.facts = facts
            self.preset = preset
            self.location = location
        }

        /// Evaluates a condition; `nil` is always true.
        public func evaluate(_ condition: Condition?) -> Bool {
            guard let condition else { return true }
            switch condition {
            case .fact(let fact): return facts.contains(fact)
            case .not(let inner): return !evaluate(inner)
            case .all(let list): return list.allSatisfy { evaluate($0) }
            case .any(let list): return list.contains { evaluate($0) }
            case .preset(let preset): return self.preset == preset
            case .location(let kind): return location == kind
            }
        }
    }

    // MARK: Menus

    /// The menus of the menu bar in their fixed order.
    public enum MenuID: String, Hashable, Sendable, CaseIterable {
        /// The menus from the application menu to the hidden Debug menu.
        case app, file, edit, view, go, tools, window, help, debug

        /// The localized menu title (German: MacExplorer, Ablage, Bearbeiten, Darstellung, Gehe zu,
        /// Extras, Fenster, Hilfe).
        public var title: String { locDynamic(titleKey) }

        var titleKey: String {
            switch self {
            case .app: locKey("menu.app.title")
            case .file: locKey("menu.file.title")
            case .edit: locKey("menu.edit.title")
            case .view: locKey("menu.view.title")
            case .go: locKey("menu.go.title")
            case .tools: locKey("menu.tools.title")
            case .window: locKey("menu.window.title")
            case .help: locKey("menu.help.title")
            case .debug: locKey("menu.debug.title")
            }
        }
    }

    /// One menu of the menu bar.
    public struct Menu: Identifiable, Hashable, Sendable {
        /// The menu.
        public let id: MenuID
        /// The items of the menu.
        public let elements: [Element]
        /// The Debug menu is hidden until ⌥-click on the Help menu title or `--debug-menu` (plan §4.7).
        public let isHiddenByDefault: Bool

        /// The localized menu title.
        public var title: String { id.title }
    }

    /// The menu bar (Appendix A §4, with the D-56 additions).
    public static let menuBar: [Menu] = makeMenuBar()

    /// The Dock menu (CMD-431, CMD-509, D-56).
    public static let dockMenu: [Element] = makeDockMenu()

    /// The menu with `id`.
    public static func menu(_ id: MenuID) -> Menu {
        menuBar.first { $0.id == id } ?? Menu(id: id, elements: [], isHiddenByDefault: false)
    }

    /// Containers and commands that are not in the menu bar by design (Appendix A §4 rules).
    public static let menuBarExclusions: Set<CommandID> = [
        .viewLayoutMenu, .viewSeeMore, .fileMoreOptionsMenu, .fileManageFileMenu, .cloudProviderMenu,
        .shareShare, .appGlobalNewWindow, .appGlobalSearch,
        // The buttons of the access-denied page (DEV-162) act on the folder the page shows.
        .fileOpenAsAdministrator, .fileGetAccessPermanently,
        // The default item of a workspace row; the menu bar opens workspaces by name (TAB-085).
        .workspaceOpen,
        // The section moves act on the heading that was clicked; a heading cannot be selected
        // (PANE-169). Settings ▸ Navigation has the order for the keyboard.
        .navMoveSectionUp, .navMoveSectionDown,
    ]

    /// Every command reachable from the menu bar (items, submenu children and alternates, all presets).
    public static let menuBarCommands: Set<CommandID> = Set(menuBar.flatMap { commandIDs(in: $0.elements) })

    /// True when `id` appears in the menu bar.
    public static func menuBarContains(_ id: CommandID) -> Bool {
        menuBarCommands.contains(CommandCatalog.canonicalID(for: id))
    }

    /// The commands of `elements` in order, including submenu children and alternates.
    public static func commandIDs(in elements: [Element], includingAlternates: Bool = true) -> [CommandID] {
        var result: [CommandID] = []
        func walk(_ list: [Element]) {
            for element in list {
                guard case .item(let item) = element else { continue }
                result.append(item.command)
                if includingAlternates, let alternate = item.alternate { result.append(alternate.command) }
                walk(item.children)
            }
        }
        walk(elements)
        return result
    }

    /// The fixed children of a submenu command as the menu bar defines them (Sort By, Group By,
    /// New, Compress To …), so that context menus and command bar menus share one definition.
    public static func children(of command: CommandID) -> [Element]? {
        func find(_ list: [Element]) -> [Element]? {
            for element in list {
                guard case .item(let item) = element else { continue }
                if item.command == command, item.presentation == .submenu { return item.children }
                if let found = find(item.children) { return found }
            }
            return nil
        }
        for menu in menuBar {
            if let found = find(menu.elements) { return found }
        }
        return nil
    }

    /// The elements with the preset-dependent alternates resolved: where the relation does not
    /// hold in `preset`, the alternate becomes a normal item directly below its base.
    public static func resolved(_ elements: [Element], for preset: KeyBindingPreset) -> [Element] {
        var result: [Element] = []
        for element in elements {
            guard case .item(var item) = element else {
                result.append(element)
                continue
            }
            item.children = resolved(item.children, for: preset)
            if let alternate = item.alternate, !alternate.presets.contains(preset) {
                item.alternate = nil
                result.append(.item(item))
                result.append(.item(Item(alternate.command, condition: alternate.condition)))
            } else {
                result.append(.item(item))
            }
        }
        return result
    }

    /// Removes the items whose condition is false in `context` (recursively, alternates included)
    /// and collapses separators.
    public static func filtered(_ elements: [Element], in context: Context) -> [Element] {
        var result: [Element] = []
        for element in elements {
            guard case .item(var item) = element else {
                result.append(element)
                continue
            }
            guard context.evaluate(item.condition) else { continue }
            if let alternate = item.alternate, !context.evaluate(alternate.condition) { item.alternate = nil }
            item.children = filtered(item.children, in: context)
            result.append(.item(item))
        }
        return collapsingSeparators(result)
    }

    /// Removes leading, trailing and doubled separators (Appendix A §5.1), recursively.
    public static func collapsingSeparators(_ elements: [Element]) -> [Element] {
        var result: [Element] = []
        for element in elements {
            switch element {
            case .separator:
                if let last = result.last, last != .separator { result.append(element) }
            case .item(var item):
                item.children = collapsingSeparators(item.children)
                result.append(.item(item))
            default:
                result.append(element)
            }
        }
        while result.last == .separator { result.removeLast() }
        return result
    }

    // MARK: Merged dynamic groups (File ▸ New ▸ templates)

    /// One entry of a group whose dynamic source merges with its fixed siblings: a fixed command
    /// item of the layout or one run-time entry of the source.
    public enum MergedEntry<Entry> {
        /// A fixed item of the group (Bitmap Image, Compressed (zipped) Folder …).
        case fixed(Item)
        /// A run-time entry of the dynamic source (Microsoft Word Document, a user template …).
        case dynamic(Entry)
    }

    /// The fixed command items that share the separator-delimited group with `source` (the
    /// items that the source's entries are sorted together with), `nil` when `elements` holds
    /// no such source or it does not merge (``DynamicSource/mergesWithSiblings``).
    ///
    /// For File ▸ New ▸ these are Bitmap Image, Compressed (zipped) Folder, Rich Text Document
    /// and Text Document; Folder, Alias…, Symbolic Link… and Hard Link… stay above the separator.
    public static func mergedSiblings(of source: DynamicSource, in elements: [Element]) -> [Item]? {
        guard source.mergesWithSiblings else { return nil }
        var group: [Element] = []
        var groups: [[Element]] = []
        for element in elements {
            if element == .separator {
                groups.append(group)
                group = []
            } else {
                group.append(element)
            }
        }
        groups.append(group)
        func holdsSource(_ element: Element) -> Bool {
            switch element {
            case .dynamic(let found): found == source
            case .item(let item): item.presentation == .inline && item.dynamicSources.contains(source)
            default: false
            }
        }
        guard let match = groups.first(where: { $0.contains(where: holdsSource) }) else { return nil }
        return match.compactMap { element in
            guard case .item(let item) = element, !holdsSource(element) else { return nil }
            return item
        }
    }

    /// The fixed siblings and the run-time entries of a merging source sorted together by their
    /// titles, the Windows ShellNew order of File ▸ New ▸ (OPS-096): one alphabetical list of
    /// "Bitmap Image", "Compressed (zipped) Folder", "Microsoft Word Document", "Pages Document",
    /// "Rich Text Document", "Text Document" and the user templates, compared case- and
    /// diacritic-insensitively with numbers by value in the UI language („Bitmapbild“,
    /// „Microsoft Word-Dokument“, „RTF-Dokument“, „Textdokument“, „ZIP-komprimierter Ordner“).
    /// Equal titles keep the fixed item first, then the entries in their given order.
    public static func merged<Entry>(
        fixed: [Item],
        dynamic: [Entry],
        title: (Entry) -> String,
        locale: Locale = LocalizationOverride.formattingLocale
    ) -> [MergedEntry<Entry>] {
        let comparator = NaturalCompare(numeric: true, locale: locale)
        var rows: [(key: NaturalCompare.SortKey, rank: Int, entry: MergedEntry<Entry>)] = []
        for (index, item) in fixed.enumerated() {
            let text = CommandCatalog.descriptor(for: item.command)?.title(for: item.title ?? .standard) ?? item.command.rawValue
            rows.append((comparator.sortKey(for: text), index, .fixed(item)))
        }
        for (index, entry) in dynamic.enumerated() {
            rows.append((comparator.sortKey(for: title(entry)), fixed.count + index, .dynamic(entry)))
        }
        rows.sort { lhs, rhs in
            switch comparator.compare(lhs.key, rhs.key) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: lhs.rank < rhs.rank
            }
        }
        return rows.map(\.entry)
    }

    // MARK: Titles of fixed dynamic entries

    /// The localized title of the default app in Open With ("Preview (default)").
    public static func defaultAppTitle(_ appName: String) -> String {
        loc("menu.dynamic.defaultApp \(appName)")
    }

    /// "Choose Folder…", the last entry of Extract To ▸ (payload `chooseFolder`).
    public static var chooseFolderTitle: String { loc("menu.dynamic.chooseFolder") }

    /// "Remove from List", the ⌥ alternate of a Frequent Folders entry.
    public static var removeFromListTitle: String { loc("menu.dynamic.removeFromList") }

    /// "All Collections", the first entry of the Gallery collection menu.
    public static var allCollectionsTitle: String { loc("menu.dynamic.allCollections") }
}

// MARK: - Element construction helpers

public extension MenuLayout.Element {
    /// A plain command item.
    static func command(
        _ id: CommandID,
        title: CommandDescriptor.TitleSelection? = nil,
        when condition: MenuLayout.Condition? = nil,
        alternate: MenuLayout.Alternate? = nil,
        isDefault: Bool = false
    ) -> Self {
        .item(MenuLayout.Item(id, title: title, condition: condition, alternate: alternate, isDefault: isDefault))
    }

    /// A submenu with fixed children.
    static func submenu(
        _ id: CommandID,
        title: CommandDescriptor.TitleSelection? = nil,
        when condition: MenuLayout.Condition? = nil,
        alternate: MenuLayout.Alternate? = nil,
        _ children: [MenuLayout.Element]
    ) -> Self {
        .item(MenuLayout.Item(id, title: title, condition: condition, alternate: alternate, presentation: .submenu, children: children))
    }

    /// A submenu whose items come from a dynamic source, followed by fixed trailing elements.
    static func dynamicSubmenu(
        _ id: CommandID,
        _ source: MenuLayout.DynamicSource,
        when condition: MenuLayout.Condition? = nil,
        alternate: MenuLayout.Alternate? = nil,
        trailing: [MenuLayout.Element] = []
    ) -> Self {
        .item(MenuLayout.Item(id, condition: condition, alternate: alternate, presentation: .submenu, children: [.dynamic(source)] + trailing))
    }

    /// A dynamic list expanded in place.
    static func inline(_ id: CommandID, _ source: MenuLayout.DynamicSource, when condition: MenuLayout.Condition? = nil) -> Self {
        .item(MenuLayout.Item(id, condition: condition, presentation: .inline, children: [.dynamic(source)]))
    }

    /// A palette row (the Tags colour row).
    static func palette(_ id: CommandID, _ children: [MenuLayout.Element]) -> Self {
        .item(MenuLayout.Item(id, presentation: .palette, children: children))
    }
}

public extension MenuLayout.Condition {
    /// Shorthand for `.fact(fact)`.
    static func has(_ fact: MenuLayout.Fact) -> Self { .fact(fact) }
    /// Shorthand for `.not(.fact(fact))`.
    static func lacks(_ fact: MenuLayout.Fact) -> Self { .not(.fact(fact)) }
}
