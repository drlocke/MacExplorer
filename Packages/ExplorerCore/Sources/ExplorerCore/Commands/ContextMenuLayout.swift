import Foundation

/// The clicked or focused target of a context menu (``ContextMenuLayout/Target``).
public typealias ContextMenuTarget = ContextMenuLayout.Target

/// The declarative context menus of every target kind (Appendix A §5) and their construction
/// rules (§5.1, CMD-190, CMD-191, CMD-192, CMD-205, CMD-246, CMD-256, CMD-511, D-68).
///
/// ``elements(for:)`` returns the default (compact) item list of a target kind with the shared
/// blocks ([OPEN-FILE], [CLIP], [MORE-FILE] …) expanded in place. ``resolve(_:options:)``
/// applies the construction rules for one concrete target: conditions, hidden commands, the
/// Mac-additions switch, Manage File grouping, Option alternates, compact or full style, Quick
/// Actions placement, Services at the end (D-68), Properties position, the icon row, count-aware
/// titles and separator collapsing. `ContextMenuBuilder` (ExplorerDesign) then applies the
/// handlers' states (items reported hidden are dropped, unavailable ones disabled), collapses
/// separators again with ``MenuLayout/collapsingSeparators(_:)`` and builds the `NSMenu`.
public enum ContextMenuLayout {
    /// The target kinds of Appendix A §5.
    public enum TargetKind: String, Hashable, Sendable, CaseIterable {
        /// Items in the item list, also search results with the `searchResult` fact (§5.2–§5.10).
        case file, folder, multipleItems, folderBackground, application, alias, image, archive, archiveEntry, diskImage
        /// Volumes and the network (§5.11–§5.14).
        case internalVolume, removableVolume, networkVolume, networkHost, savedNetworkLocation, networkBackground
        /// Cameras, iPhones and iPads browsed through Image Capture (DEV-028, DEV-029).
        case device
        /// The Trash (§5.15–§5.16).
        case trashBackground, trashItem
        /// Items on Home (§5.17).
        case homePinnedFolder, homeFrequentFolder, homeFavorite, homeRecentItem, homeRecommended
        /// Section headers and the background of Home (§5.17).
        case homeQuickAccessHeader, homeRecentHeader, homeSectionHeader, homeBackground
        /// This Mac (§5.18).
        case thisMacStandardFolder, thisMacBackground
        /// Navigation pane nodes: Home, Gallery, cloud roots and Quick access pins (§5.19).
        case navigationHome, navigationGallery, navigationCloudRoot, navigationPin, navigationMissingPin
        /// Navigation pane nodes: folders, This Mac and local volumes (§5.19).
        case navigationFolder, navigationThisMac, navigationInternalVolume, navigationRemovableVolume
        /// Navigation pane nodes: the network and the Libraries root (§5.19).
        case navigationNetworkVolume, navigationNetwork, navigationNetworkHost, navigationLibrariesRoot
        /// Navigation pane nodes: libraries, tags, the Trash and the pane background (§5.19).
        case navigationLibrary, navigationTagsHeader, navigationTag, navigationTrash, navigationBackground
        /// Navigation pane nodes: a workspace, and the heading of the section (§5.19).
        case navigationWorkspace, navigationWorkspacesHeader
        /// Servers in the navigation pane and on the overview: a server, a group, one way in, and the
        /// heading or background (§5.30).
        case server, serverGroup, serverWay, serversHeader
        /// Window chrome: address bar, tabs and list headers (§5.20–§5.23).
        case breadcrumbSegment, addressField, tab, tabStripBackground, columnHeader, groupHeader
        /// Search results, libraries, tags and Gallery (§5.24–§5.27).
        case searchResultsBackground, library, tagViewBackground, tagToken, galleryItem
        /// The status bar and the command bar (§5.28–§5.29).
        case statusBar, commandBar

        /// True for the menus of file-system items (they carry Services, which every menu places
        /// at its end, D-68, and the count-aware titles).
        public var isItemMenu: Bool {
            switch self {
            case .file, .folder, .multipleItems, .application, .alias, .image, .archive, .diskImage, .galleryItem: true
            default: false
            }
        }

        /// True for targets that are folders (titles such as "Open Folder Location").
        public var isFolderLike: Bool {
            switch self {
            case .folder, .homePinnedFolder, .homeFrequentFolder, .thisMacStandardFolder, .navigationPin, .navigationFolder,
                 .internalVolume, .removableVolume, .networkVolume, .navigationInternalVolume, .navigationRemovableVolume,
                 .navigationNetworkVolume, .navigationCloudRoot: true
            default: false
            }
        }
    }

    /// The clicked or focused target of a context menu.
    public struct Target: Hashable, Sendable {
        /// The kind of target.
        public var kind: TargetKind
        /// The number of targeted items (count-aware titles when > 1).
        public var itemCount: Int
        /// What is known about the target, the pasteboard and the environment.
        public var facts: Set<MenuLayout.Fact>
        /// The active location.
        public var location: MenuLayout.LocationKind?

        /// A target; one item without facts by default.
        public init(kind: TargetKind, itemCount: Int = 1, facts: Set<MenuLayout.Fact> = [], location: MenuLayout.LocationKind? = nil) {
            self.kind = kind
            self.itemCount = itemCount
            self.facts = facts
            self.location = location
        }
    }

    /// The settings of *Settings ▸ Files ▸ Context menus* (Appendix B §B.2.6) plus the preset.
    public struct Options: Hashable, Sendable {
        /// `files.contextMenu.style`. ⌥- or ⇧-secondary-click (and ⇧F10 with ⌥) open `.full` once.
        public enum Style: String, Hashable, Sendable, CaseIterable, Codable {
            /// The Windows 11 menu with More Options ▸ (default).
            case compact
            /// Every command in the main menu (classic style).
            case full
        }

        /// `files.contextMenu.clipboardCommands`.
        public enum ClipboardCommands: String, Hashable, Sendable, CaseIterable, Codable {
            /// Cut, Copy, Rename … as menu items (default).
            case menuItems
            /// The Windows 11 icon row at the top or bottom of the menu.
            case iconRow
        }

        /// `files.contextMenu.quickActions`.
        public enum QuickActionsPlacement: String, Hashable, Sendable, CaseIterable, Codable {
            /// Quick Actions ▸ as a submenu (default).
            case submenu
            /// The quick actions inline in the main menu.
            case mainMenu
        }

        /// `files.contextMenu.style`: compact (Windows 11) or full (classic).
        public var style: Style
        /// `files.contextMenu.groupManageFile` (CMD-205).
        public var groupManageFile: Bool
        /// `files.contextMenu.clipboardCommands`: menu items or the icon row.
        public var clipboardCommands: ClipboardCommands
        /// `files.contextMenu.propertiesAtBottom`; off moves Properties… into the first group.
        public var propertiesAtBottom: Bool
        /// `files.contextMenu.quickActions`: a submenu or the main menu.
        public var quickActions: QuickActionsPlacement
        /// `files.contextMenu.macAdditions`; off removes Quick Look, Tags, Show in Finder and Services.
        public var macAdditions: Bool
        /// `files.contextMenu.hiddenCommands`.
        public var hiddenCommands: Set<CommandID>
        /// The key binding preset (Option alternates depend on it).
        public var preset: KeyBindingPreset

        /// Options; the defaults are those of Appendix B.
        public init(
            style: Style = .compact,
            groupManageFile: Bool = false,
            clipboardCommands: ClipboardCommands = .menuItems,
            propertiesAtBottom: Bool = true,
            quickActions: QuickActionsPlacement = .submenu,
            macAdditions: Bool = true,
            hiddenCommands: Set<CommandID> = [],
            preset: KeyBindingPreset = .windows
        ) {
            self.style = style
            self.groupManageFile = groupManageFile
            self.clipboardCommands = clipboardCommands
            self.propertiesAtBottom = propertiesAtBottom
            self.quickActions = quickActions
            self.macAdditions = macAdditions
            self.hiddenCommands = hiddenCommands
            self.preset = preset
        }
    }

    /// A context menu after the construction rules.
    public struct Resolved: Hashable, Sendable {
        /// The menu items.
        public var elements: [MenuLayout.Element]
        /// The commands of the icon row, in row order (empty unless the icon row is on). The row
        /// is placed at the top of the menu, or at the bottom when the menu opens upwards.
        public var iconRow: [CommandID]
    }

    // MARK: Rules data

    /// The Option alternates of context menus (§5.1, CMD-192).
    public static let optionAlternates: [CommandID: MenuLayout.Alternate] = [
        .fileOpen: MenuLayout.Alternate(.fileOpenAndCloseWindow),
        .fileOpenWith: MenuLayout.Alternate(.fileAlwaysOpenWith),
        .editCopyAsPath: MenuLayout.Alternate(.editCopyAsPathUnquoted, presets: [.windows]),
        .fileMoveToTrash: MenuLayout.Alternate(.fileDeletePermanently),
        .toolsOpenInTerminal: MenuLayout.Alternate(.toolsOpenInTerminalTab),
        .driveEject: MenuLayout.Alternate(.driveEjectForWindows, condition: .has(.fatOrExFAT), suppressesKeyEquivalents: true),
        .shareAirDrop: MenuLayout.Alternate(.shareSendToBluetooth, condition: .has(.bluetoothFileExchangeInstalled)),
        .editPaste: MenuLayout.Alternate(.editMoveItemHere),
        .fileQuickLook: MenuLayout.Alternate(.fileQuickLookFullScreen, presets: [.finder]),
    ]

    /// The commands of the icon row in row order (CMD-246); `share.shareMenu` is replaced by
    /// `share.share` in the row, and Paste is in the row only for folders and backgrounds.
    public static let iconRowCommands: [CommandID] = [.editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash]

    /// The commands that move into Manage File ▸ with `groupManageFile`, in submenu order (CMD-205).
    public static let manageFileCommands: [CommandID] = [
        .archiveCompressToMenu, .editCopyAsPath, .imageRotateRight, .imageRotateLeft, .imageSetDesktopPicture,
    ]

    /// The Mac additions removed by `macAdditions` off (CMD-257).
    public static let macAdditionCommands: Set<CommandID> = [.fileQuickLook, .fileTags, .fileEditTags, .fileShowInFinder, .appServices]

    /// Commands whose count variant counts the targets (the Paste counts count pasteboard items).
    public static let targetCountCommands: Set<CommandID> = Set(
        CommandCatalog.descriptors.filter { $0.parameterizedTitles.contains(.count) }.map(\.id)
    ).subtracting([.editPaste, .editMoveItemHere])

    // MARK: Resolution

    /// Applies the construction rules of §5.1 to the layout of `target.kind`.
    public static func resolve(_ target: Target, options: Options = Options()) -> Resolved {
        let context = MenuLayout.Context(facts: target.facts, preset: options.preset, location: target.location)
        var elements = elements(for: target.kind)
        if target.facts.contains(.searchResult) {
            elements = insertingOpenFileLocation(into: elements, folderLike: target.kind.isFolderLike)
        }
        elements = MenuLayout.filtered(elements, in: context)
        // Hidden commands may be stored under an alias ID (`search.copySearchLink`, D-56).
        let hiddenCommands = Set(options.hiddenCommands.map(CommandCatalog.canonicalID(for:)))
        elements = removing(hiddenCommands, from: elements)
        if !options.macAdditions { elements = removing(macAdditionCommands, from: elements) }
        if options.groupManageFile { elements = groupingManageFile(elements) }
        elements = attachingAlternates(to: elements, context: context, hidden: hiddenCommands)
        elements = applyingStyle(options.style, to: elements)
        if options.quickActions == .mainMenu { elements = inliningQuickActions(elements) }
        elements = movingServicesToEnd(elements)
        if !options.propertiesAtBottom { elements = movingPropertiesToFirstGroup(elements) }
        var iconRow: [CommandID] = []
        if options.clipboardCommands == .iconRow {
            (elements, iconRow) = extractingIconRow(from: elements, kind: target.kind)
        }
        if target.itemCount > 1 { elements = applyingCounts(target.itemCount, to: elements) }
        elements = removingEmptySubmenus(MenuLayout.collapsingSeparators(elements))
        return Resolved(elements: MenuLayout.collapsingSeparators(elements), iconRow: iconRow)
    }

    /// The first group of a menu (the elements before the first separator).
    static func firstGroupEnd(_ elements: [MenuLayout.Element]) -> Int {
        elements.firstIndex(of: .separator) ?? elements.count
    }

    private static func insertingOpenFileLocation(into elements: [MenuLayout.Element], folderLike: Bool) -> [MenuLayout.Element] {
        guard !MenuLayout.commandIDs(in: elements).contains(.fileOpenFileLocation) else { return elements }
        var result = elements
        let item = MenuLayout.Element.command(.fileOpenFileLocation, title: folderLike ? .variant(.folderLocation) : nil)
        result.insert(item, at: firstGroupEnd(elements))
        return result
    }

    private static func removing(_ commands: Set<CommandID>, from elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        guard !commands.isEmpty else { return elements }
        return elements.compactMap { element in
            guard case .item(var item) = element else { return element }
            if commands.contains(item.command) { return nil }
            if let alternate = item.alternate, commands.contains(alternate.command) { item.alternate = nil }
            item.children = removing(commands, from: item.children)
            return .item(item)
        }
    }

    private static func groupingManageFile(_ elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        var moved: [CommandID: MenuLayout.Element] = [:]
        var remaining: [MenuLayout.Element] = []
        for element in elements {
            if case .item(let item) = element, manageFileCommands.contains(item.command), moved[item.command] == nil {
                moved[item.command] = element
            } else {
                remaining.append(element)
            }
        }
        guard !moved.isEmpty else { return elements }
        let children = manageFileCommands.compactMap { moved[$0] }
        let submenu = MenuLayout.Element.submenu(.fileManageFileMenu, children)
        let end = firstGroupEnd(remaining)
        remaining.insert(contentsOf: [.separator, submenu, .separator], at: end)
        return remaining
    }

    private static func attachingAlternates(to elements: [MenuLayout.Element], context: MenuLayout.Context, hidden: Set<CommandID>) -> [MenuLayout.Element] {
        elements.map { element in
            guard case .item(var item) = element else { return element }
            if item.alternate == nil, let alternate = optionAlternates[item.command], alternate.presets.contains(context.preset),
               context.evaluate(alternate.condition), !hidden.contains(alternate.command) {
                item.alternate = alternate
            } else if let alternate = item.alternate, !alternate.presets.contains(context.preset) {
                item.alternate = nil
            }
            item.children = attachingAlternates(to: item.children, context: context, hidden: hidden)
            return .item(item)
        }
    }

    private static func applyingStyle(_ style: Options.Style, to elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        guard style == .full else { return elements }
        var result: [MenuLayout.Element] = []
        for element in elements {
            if case .item(let item) = element, item.command == .fileMoreOptionsMenu {
                result.append(.separator)
                result.append(contentsOf: item.children)
                result.append(.separator)
            } else {
                result.append(element)
            }
        }
        return result
    }

    private static func inliningQuickActions(_ elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        elements.map { element in
            guard case .item(var item) = element else { return element }
            if item.command == .toolsQuickActions { item.presentation = .inline }
            item.children = inliningQuickActions(item.children)
            return .item(item)
        }
    }

    /// Services always end a context menu (D-68), after Properties.
    private static func movingServicesToEnd(_ elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        var services: [MenuLayout.Element] = []
        var result: [MenuLayout.Element] = []
        for element in elements {
            if case .item(let item) = element, item.command == .appServices {
                services.append(element)
            } else {
                result.append(element)
            }
        }
        guard !services.isEmpty else { return elements }
        return result + [.separator] + services
    }

    private static func movingPropertiesToFirstGroup(_ elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        guard let index = elements.firstIndex(where: { if case .item(let item) = $0 { item.command == .fileProperties } else { false } }) else {
            return elements
        }
        var result = elements
        let properties = result.remove(at: index)
        result = MenuLayout.collapsingSeparators(result)
        result.insert(properties, at: firstGroupEnd(result))
        return result
    }

    private static func extractingIconRow(from elements: [MenuLayout.Element], kind: TargetKind) -> ([MenuLayout.Element], [CommandID]) {
        let pasteAllowed: Set<TargetKind> = [.folder, .folderBackground, .navigationFolder, .navigationPin, .homePinnedFolder, .thisMacStandardFolder]
        var present: Set<CommandID> = []
        var result: [MenuLayout.Element] = []
        for element in elements {
            guard case .item(let item) = element else {
                result.append(element)
                continue
            }
            switch item.command {
            case .editCut, .editCopy, .fileRename, .fileMoveToTrash:
                present.insert(item.command)
            case .editPaste where pasteAllowed.contains(kind):
                present.insert(item.command)
            case .shareShareMenu:
                present.insert(.shareShare)
            case .fileDeletePermanently where kind == .trashItem:
                present.insert(.fileMoveToTrash)
            default:
                result.append(element)
            }
        }
        return (result, iconRowCommands.filter { present.contains($0) })
    }

    private static func applyingCounts(_ count: Int, to elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        elements.map { element in
            guard case .item(var item) = element else { return element }
            if item.title == nil, targetCountCommands.contains(item.command) { item.title = .count(count) }
            item.children = applyingCounts(count, to: item.children)
            return .item(item)
        }
    }

    private static func removingEmptySubmenus(_ elements: [MenuLayout.Element]) -> [MenuLayout.Element] {
        elements.compactMap { element in
            guard case .item(var item) = element else { return element }
            item.children = removingEmptySubmenus(item.children)
            if item.presentation == .submenu || item.presentation == .palette {
                let hasContent = item.children.contains { $0 != .separator }
                if !hasContent { return nil }
            }
            return .item(item)
        }
    }
}
