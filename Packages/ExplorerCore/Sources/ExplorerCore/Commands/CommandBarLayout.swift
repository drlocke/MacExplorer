import Foundation

/// The Windows 11 command bar (row 3 of the window): base layout, contextual groups, the See
/// more (…) overflow menu, the ▾ menus and the label, collapse and tooltip rules (Appendix A §6,
/// CMD-001, CMD-012, CMD-019, CMD-510, D-14, D-17, D-56).
///
/// `CommandBarView` (ExplorerChromeUI) builds its buttons from ``arrangement(of:hasContextualGroups:)``
/// with the user's stored layout (`ui.commandBar.items`, `CommandBarLayoutStore`) or ``defaultItems``,
/// asks ``contextualItems(for:)`` on every location or selection change, and presents buttons as
/// ``presentation(of:isContextual:mode:collapseStage:)`` says while the window narrows.
public enum CommandBarLayout {
    /// `view.commandBarLabels` (Appendix A §6.4).
    public enum LabelMode: String, CaseIterable, Hashable, Sendable, Codable {
        /// Labels collapse to icons as the window narrows (default).
        case automatic
        /// Every button keeps its label.
        case alwaysShowLabels
        /// Every button shows only its icon.
        case iconsOnly

        /// The localized title ("Automatic", "Always Show Labels", "Icons Only").
        public var title: String {
            switch self {
            case .automatic: loc("commandBar.labels.automatic")
            case .alwaysShowLabels: loc("commandBar.labels.alwaysShowLabels")
            case .iconsOnly: loc("commandBar.labels.iconsOnly")
            }
        }
    }

    /// How one button is drawn.
    public enum Presentation: String, Hashable, Sendable {
        /// The icon without a label.
        case iconOnly
        /// The icon with its label.
        case iconAndLabel
    }

    /// One slot of the bar.
    public enum Element: Hashable, Sendable {
        /// A command button.
        case command(CommandID)
        /// A separator.
        case separator
        /// Where the contextual groups of ``contextualItems(for:)`` appear.
        case contextualGroups
        /// The flexible space before the trailing items.
        case flexibleSpace
    }

    // MARK: Base layout

    /// The default base items in bar order (§6.1, `ui.commandBar.items` default): New ▾ | Cut,
    /// Copy, Paste, Rename, Share, Delete | Sort ▾, View ▾, Filter ▾ (every location, D-14) |
    /// … ‖ Two Folders, Details.
    public static let defaultItems: [CommandID] = [
        .fileNewMenu, .editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash,
        .sortMenu, .viewLayoutMenu, .viewFilterMenu, .viewSeeMore, .viewTwoFolders, .viewDetailsPane,
    ]

    /// The clipboard group (items 2–7): always icon-only, never overflows.
    public static let clipboardGroup: [CommandID] = [.editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash]

    /// The items right of the flexible space, in this order.
    public static let trailingItems: [CommandID] = [.viewSeeMore, .viewTwoFolders, .viewDetailsPane]

    /// Items that never move into "…".
    public static let neverOverflow: Set<CommandID> = Set(clipboardGroup + [.fileNewMenu, .viewSeeMore, .viewTwoFolders, .viewDetailsPane])

    /// Items the user cannot remove ("…" holds the overflow and the entry to the customization sheet).
    public static let requiredItems: Set<CommandID> = [.viewSeeMore]

    /// The primary click of a split button (New ▾ creates a folder).
    public static func primaryAction(of command: CommandID) -> CommandID? {
        command == .fileNewMenu ? .fileNewFolder : nil
    }

    /// Items that exist only as contextual buttons: Search Options ▾ appears while a search or
    /// tag view is shown and cannot be pinned to the base bar (SRCH-082, like Windows).
    public static let contextualOnlyItems: Set<CommandID> = [.searchOptionsMenu]

    /// The commands the Customize Command Bar sheet offers: every provided command of kind
    /// action, toggle or submenu, plus the dynamic-list items of the default layout (Filter ▾), in
    /// catalog order (the sheet groups them by category, D-17); never the contextual-only items.
    public static var customizableCommands: [CommandDescriptor] {
        CommandCatalog.descriptors.filter {
            $0.isProvided && !contextualOnlyItems.contains($0.id) && ($0.kind != .dynamicList || defaultItems.contains($0.id))
        }
    }

    private static let customizableIDs: Set<CommandID> = Set(customizableCommands.map(\.id))

    /// Cleans a stored layout: aliases are canonicalized, unknown, duplicate and non-customizable
    /// IDs are dropped (the store logs them), and "…" is re-added before Details when missing.
    public static func sanitized(_ stored: [CommandID]) -> (items: [CommandID], dropped: [CommandID]) {
        var items: [CommandID] = []
        var dropped: [CommandID] = []
        for raw in stored {
            let id = CommandCatalog.canonicalID(for: raw)
            guard customizableIDs.contains(id), !items.contains(id) else {
                dropped.append(raw)
                continue
            }
            items.append(id)
        }
        for required in requiredItems.sorted() where !items.contains(required) {
            if let details = items.firstIndex(where: { $0 == .viewTwoFolders || $0 == .viewDetailsPane }) {
                items.insert(required, at: details)
            } else {
                items.append(required)
            }
        }
        return (items, dropped)
    }

    /// The separator group of a base item.
    enum Group: Equatable {
        case new, clipboard, viewMenus, other
    }

    static func group(of command: CommandID) -> Group {
        if command == .fileNewMenu { return .new }
        if clipboardGroup.contains(command) { return .clipboard }
        if [CommandID.sortMenu, .viewLayoutMenu, .viewFilterMenu].contains(command) { return .viewMenus }
        return .other
    }

    /// The bar for a base layout: leading items with separators between their groups, a separator
    /// and the contextual groups (only when there are any), the flexible space, then "…" and Details.
    public static func arrangement(of items: [CommandID], hasContextualGroups: Bool) -> [Element] {
        let leading = items.filter { !trailingItems.contains($0) }
        var result: [Element] = []
        var previous: Group?
        for item in leading {
            let current = group(of: item)
            if let previous, previous != current { result.append(.separator) }
            result.append(.command(item))
            previous = current
        }
        if hasContextualGroups {
            if !result.isEmpty { result.append(.separator) }
            result.append(.contextualGroups)
        }
        result.append(.flexibleSpace)
        for item in trailingItems where items.contains(item) {
            result.append(.command(item))
        }
        return result
    }

    // MARK: Contextual groups (§6.2)

    /// What the bar knows about the window when it computes the contextual groups.
    public struct Context: Hashable, Sendable {
        /// The kind of the active location.
        public var location: MenuLayout.LocationKind
        /// Selection facts: `hasSelection`, `hostSelected`, `offersScreenSharing`,
        /// `mountedShareSelected`, `archiveSelected`, `allImages`, `diskImagesSelected`,
        /// `ejectableVolumesSelected`, `driveSelected`.
        public var facts: Set<MenuLayout.Fact>

        /// A context.
        public init(location: MenuLayout.LocationKind, facts: Set<MenuLayout.Fact> = []) {
            self.location = location
            self.facts = facts
        }
    }

    /// A contextual button.
    public struct ContextualItem: Hashable, Sendable {
        /// The command of the button.
        public let command: CommandID
        /// The title the button asks for, `nil` for the command bar title.
        public let title: CommandDescriptor.TitleSelection?
        /// The contextual group the button belongs to.
        public let group: ContextualGroup
    }

    /// The contextual groups in their fixed order: the two folders, the location groups, then the
    /// selection groups.
    public enum ContextualGroup: String, CaseIterable, Hashable, Sendable {
        /// The location groups (This Mac … Library), then the selection groups (Images, Disk images,
        /// Ejectable volumes).
        case twoFolders, comparison, thisMac, network, servers, trash, gallery, search, archive, library, images, diskImages, ejectableVolumes

        /// True for the groups that depend on the location.
        public var isLocationGroup: Bool {
            switch self {
            case .twoFolders, .images, .diskImages, .ejectableVolumes: false
            default: true
            }
        }
    }

    /// The contextual buttons for a window state, in bar order. They appear and disappear (never
    /// shown disabled); Home and plain folders have none.
    public static func contextualItems(for context: Context) -> [ContextualItem] {
        var result: [ContextualItem] = []
        func add(_ group: ContextualGroup, _ command: CommandID, title: CommandDescriptor.TitleSelection? = nil) {
            result.append(ContextualItem(command: command, title: title, group: group))
        }
        let facts = context.facts
        if facts.contains(.twoFolders) {
            // The arrow points at the folder beside the active one (TAB-084).
            let label: CommandDescriptor.TitleSelection = .variant(facts.contains(.otherSideIsLeading) ? .commandBarLeading : .commandBar)
            add(.twoFolders, .editCopyToOtherSide, title: label)
            add(.twoFolders, .editMoveToOtherSide, title: label)
            add(.twoFolders, .viewSwapSides)
        }
        switch context.location {
        case .thisMac:
            if facts.contains(.driveSelected) { add(.thisMac, .toolsAnalyzeDiskSpace) }
            add(.thisMac, .networkConnectToServer)
            add(.thisMac, .networkDisconnectNetworkDrive)
        case .network, .networkHost:
            add(.network, .networkConnectToServer)
            if facts.contains(.hostSelected) {
                add(.network, .networkConnectAs)
                if facts.contains(.offersScreenSharing) { add(.network, .networkShareScreen) }
            }
            if facts.contains(.mountedShareSelected) { add(.network, .networkDisconnect) }
        case .trash:
            add(.trash, .trashEmpty)
            if facts.contains(.hasSelection) {
                add(.trash, .trashRestore, title: .variant(.restoreSelected))
            } else {
                add(.trash, .trashRestoreAll)
            }
        case .gallery:
            add(.gallery, .viewGalleryCollection)
            add(.gallery, .imageAddPhonePhotos)
        case .searchResults, .tagView:
            add(.search, .searchOptionsMenu)
            add(.search, .searchSave)
            add(.search, .searchClose)
        case .comparison:
            add(.comparison, .compareCopyToLeft)
            add(.comparison, .compareCopyToRight)
            add(.comparison, .comparePreviousDifference)
            add(.comparison, .compareNextDifference)
            add(.comparison, .compareSwapSides)
            add(.comparison, .compareOptionsMenu)
        case .servers:
            add(.servers, .serverNew)
            add(.servers, .serverCheckAgain)
        case .library:
            add(.library, .toolsManageLibrary)
            add(.library, .toolsSetSaveLocation)
            add(.library, .toolsOptimizeLibraryFor)
        default:
            break
        }
        if context.location == .archive || facts.contains(.archiveSelected) {
            add(.archive, .archiveExtractAll)
        }
        if facts.contains(.allImages) {
            add(.images, .imageSetDesktopPicture)
            add(.images, .imageRotateLeft)
            add(.images, .imageRotateRight)
        }
        if facts.contains(.diskImagesSelected) { add(.diskImages, .driveMount) }
        if facts.contains(.ejectableVolumesSelected) { add(.ejectableVolumes, .driveEject) }
        return result
    }

    // MARK: Menus of ▾ items and See more

    /// The View ▾ menu: the eight layouts, --- Compact View, --- Show ▸ with the pane and
    /// visibility toggles (§6.1 item 9).
    public static var viewMenu: [MenuLayout.Element] {
        MenuLayout.layoutItems + [
            .separator,
            .command(.viewCompact),
            .separator,
            .submenu(.viewShowMenu, [
                .command(.viewNavigationPane), .command(.viewDetailsPane), .command(.viewPreviewPane),
                .command(.viewItemCheckBoxes), .command(.viewFileNameExtensions), .command(.viewHiddenItems),
            ]),
        ]
    }

    /// The Sort ▾ menu: the Sort By items, --- Group By ▸ (Windows 11 nests Group by in Sort, D-56).
    public static var sortMenu: [MenuLayout.Element] {
        MenuLayout.sortChildren + [.separator, .submenu(.groupMenu, MenuLayout.groupChildren)]
    }

    /// The menu a ▾ button (or an overflowed submenu item) opens, or `nil` for plain buttons.
    public static func menu(for command: CommandID) -> [MenuLayout.Element]? {
        switch command {
        case .fileNewMenu: return MenuLayout.newMenuChildren
        case .sortMenu: return sortMenu
        case .viewLayoutMenu: return viewMenu
        case .viewFilterMenu: return [.dynamic(.kindFilters), .separator, .command(.viewClearFilters)]
        case .viewGalleryCollection: return [.dynamic(.galleryCollections), .separator, .command(.viewManageCollection)]
        case .searchOptionsMenu: return MenuLayout.searchOptionsBarChildren
        case .toolsSetSaveLocation: return [.dynamic(.libraryMembers)]
        case .toolsOptimizeLibraryFor: return [.dynamic(.libraryTypes)]
        default:
            guard let descriptor = CommandCatalog.descriptor(for: command) else { return nil }
            switch descriptor.kind {
            case .submenu: return MenuLayout.children(of: command)
            case .dynamicList: return MenuLayout.children(of: command) ?? []
            default: return nil
            }
        }
    }

    /// The See more (…) menu (§6.3) for a window state; `overflowed` are the bar items that did
    /// not fit, in bar order (▾ items become submenus). Inside a cloud folder (facts
    /// ``MenuLayout/Fact/inICloudDrive`` or ``MenuLayout/Fact/inCloudProviderDomain``) it also
    /// offers iCloud Settings… or Open <Provider> (DEV-072).
    public static func seeMoreMenu(for context: Context, overflowed: [CommandID] = []) -> [MenuLayout.Element] {
        var result: [MenuLayout.Element] = [
            .command(.editUndo),
            .command(.filePinToQuickAccess),
            .separator,
            .command(.selectAll), .command(.selectNone), .command(.selectInvert),
            .separator,
            .command(.fileProperties),
            .command(.appSettings, title: .variant(.seeMore)),
        ]
        if context.location == .thisMac || context.location == .network || context.location == .networkHost {
            result += [.separator, .command(.networkMapNetworkDrive), .command(.networkDisconnectNetworkDrive), .command(.networkAddNetworkLocation)]
        }
        // Cloud folders (DEV-072): iCloud Settings… inside iCloud Drive, Open <Provider> inside
        // another File Provider domain; no quota figure anywhere.
        if context.facts.contains(.inICloudDrive) {
            result += [.separator, .command(.cloudICloudSettings)]
        } else if context.facts.contains(.inCloudProviderDomain) {
            result += [.separator, .command(.cloudOpenProviderApp)]
        }
        if context.facts.contains(.hasSelection) {
            result += [.separator, .command(.editCopyAsPath), .command(.archiveCompressToZip, title: .variant(.compressToZipFile)), .command(.toolsOpenInTerminal)]
        }
        let overflowItems: [MenuLayout.Element] = overflowed.map { command in
            if let children = menu(for: command) {
                return .submenu(command, title: commandBarTitle(for: command), children)
            }
            return .command(command, title: commandBarTitle(for: command))
        }
        if !overflowItems.isEmpty { result += [.separator] + overflowItems }
        result += [.separator, .command(.viewCustomizeCommandBar)]
        return MenuLayout.collapsingSeparators(result)
    }

    /// The command bar title selection of a command ("Sort", "Details"), `nil` for the standard title.
    public static func commandBarTitle(for command: CommandID) -> CommandDescriptor.TitleSelection? {
        guard let descriptor = CommandCatalog.descriptor(for: command), descriptor.titleKeys[.commandBar] != nil else { return nil }
        return .variant(.commandBar)
    }

    /// The label of a button.
    public static func label(for command: CommandID, title: CommandDescriptor.TitleSelection? = nil) -> String {
        guard let descriptor = CommandCatalog.descriptor(for: command) else { return command.rawValue }
        return descriptor.title(for: title ?? commandBarTitle(for: command) ?? .standard)
    }

    // MARK: Labels, collapse and overflow (§6.4)

    /// The last label-collapse stage of the Automatic mode; later stages move items into "…".
    public static let lastLabelStage = 3

    /// How a button is drawn. Collapse stages of the Automatic mode as the window narrows:
    /// 0 = full labels; 1 = contextual labels collapse; 2 = labels of New, Sort, View, Filter (and
    /// custom items) collapse; 3 = the Details label collapses. The clipboard group and "…" are
    /// always icon-only.
    public static func presentation(of command: CommandID, isContextual: Bool, mode: LabelMode, collapseStage: Int = 0) -> Presentation {
        if clipboardGroup.contains(command) || command == .viewSeeMore { return .iconOnly }
        switch mode {
        case .iconsOnly: return .iconOnly
        case .alwaysShowLabels: return .iconAndLabel
        case .automatic:
            // The arrows say where the items go, so these labels stay as long as any; ⇄ needs none.
            if command == .viewSwapSides || comparisonSymbols.contains(command) { return .iconOnly }
            if transfersToOtherSide.contains(command) || comparisonLabels.contains(command) { return collapseStage >= 3 ? .iconOnly : .iconAndLabel }
            if isContextual { return collapseStage >= 1 ? .iconOnly : .iconAndLabel }
            if command == .viewDetailsPane || command == .viewTwoFolders { return collapseStage >= 3 ? .iconOnly : .iconAndLabel }
            return collapseStage >= 2 ? .iconOnly : .iconAndLabel
        }
    }

    /// The arrows of a comparison that say everything without a label; the one beside ↑ has the
    /// label of both, and the position ("Difference 1 of 3") in a file (CMP-012).
    static let comparisonSymbols: Set<CommandID> = [.comparePreviousDifference, .compareSwapSides]

    /// The buttons of a comparison whose labels stay as long as any: both copies look alike as
    /// icons, and the third counts the differences (CMP-008, CMP-012).
    static let comparisonLabels: Set<CommandID> = [.compareCopyToLeft, .compareCopyToRight, .compareNextDifference]

    /// Copy and Move to Other Side (TAB-084).
    public static let transfersToOtherSide: Set<CommandID> = [.editCopyToOtherSide, .editMoveToOtherSide]

    /// The order in which items move into "…" once all labels collapsed: the contextual buttons
    /// from right to left, then custom base items from right to left, then Filter, View, Sort.
    /// New, the clipboard group, "…" and Details never overflow.
    public static func overflowOrder(items: [CommandID], contextual: [CommandID]) -> [CommandID] {
        let custom = items.filter { !neverOverflow.contains($0) && group(of: $0) == .other }
        let viewMenus = [CommandID.viewFilterMenu, .viewLayoutMenu, .sortMenu].filter { items.contains($0) }
        return Array(contextual.reversed()) + custom.reversed() + viewMenus
    }

    /// The tooltip "Title (shortcut)" ("Cut (⌘X)", "Rename (fn F2)"); the title alone when the
    /// command has no shortcut. The shortcut string is the effective chord from ExplorerModel.
    public static func tooltip(title: String, shortcut: String?) -> String {
        guard let shortcut, !shortcut.isEmpty else { return title }
        return loc("commandBar.tooltip \(title) \(shortcut)")
    }
}
