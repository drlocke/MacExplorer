import AppKit
import CoreGraphics
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The surface a command was invoked from (plan §4.5). Handlers use it for anchors (share
/// pickers, popovers), for surface-specific titles and to decide whether a disabled command that
/// was invoked by key reports feedback (A11Y-G121).
public nonisolated enum CommandSurface: String, Hashable, Sendable, CaseIterable {
    /// The menu bar (validation and invocation through `NSMenuItem`).
    case menuBar
    /// A context menu of an item, a background, a node, a segment or a tab.
    case contextMenu
    /// The command bar (buttons, pull-downs and the See more menu).
    case commandBar
    /// A key press handled by a view (responder bindings, D-21) or a global hot key.
    case keyboard
    /// The Dock menu.
    case dockMenu
    /// The tab strip (buttons, middle-click, empty-strip double-click).
    case tabStrip
    /// The navigation bar (Back, Forward, Up, Refresh buttons and their menus).
    case navigationBar
    /// The status bar (view buttons, activity item, filter clear button).
    case statusBar
    /// A pane's own controls (details pane actions, preview pane buttons).
    case pane
    /// A dialog or sheet button that runs a command.
    case dialog
    /// Apple Events, Services, the URL scheme and other external requests.
    case external
    /// Code (tests, other commands).
    case programmatic

    /// Whether the invocation came from the keyboard (disabled commands then give feedback
    /// instead of failing silently, A11Y-G121).
    public var isKeyboard: Bool { self == .keyboard }
}

/// The modifier keys held when a command was invoked (TAB-003 ⇧ inverts background tabs,
/// TAB-033 ⌥⌘ inverts the browse choice, CMD-192 Option alternates).
public nonisolated struct CommandModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// ⌥.
    public static let option = CommandModifiers(rawValue: 1 << 0)
    /// ⇧.
    public static let shift = CommandModifiers(rawValue: 1 << 1)
    /// ⌘.
    public static let command = CommandModifiers(rawValue: 1 << 2)
    /// ⌃.
    public static let control = CommandModifiers(rawValue: 1 << 3)

    /// The modifiers of AppKit event flags.
    public init(_ flags: NSEvent.ModifierFlags) {
        var value: CommandModifiers = []
        if flags.contains(.option) { value.insert(.option) }
        if flags.contains(.shift) { value.insert(.shift) }
        if flags.contains(.command) { value.insert(.command) }
        if flags.contains(.control) { value.insert(.control) }
        self = value
    }
}

/// The payload of a dynamic-list child or a parameterized invocation (a column of Choose
/// Details, a template of New ▸, an app of Open With ▸, a recent destination, a tag, a tab …).
public nonisolated enum CommandPayload: Hashable, Sendable {
    /// A file or folder URL (Open With app, recent destination, template file, Go ▸ recent folder).
    case url(URL)
    /// Several URLs.
    case urls([URL])
    /// A location (history menu entry, favourite, breadcrumb segment).
    case location(Location)
    /// A history entry of the tab (Back/Forward menus, NAV-074).
    case historyEntry(UUID)
    /// A property (column toggles, sort and group keys).
    case property(PropertyKey)
    /// A tag.
    case tag(TagRef)
    /// A tab of the window.
    case tab(UUID)
    /// A number (tab number of ⌘1…⌘9, zoom steps, rating values).
    case integer(Int)
    /// A text (search query, command-bar label mode, service name, template identifier).
    case string(String)
    /// A settings value (layout presets, enum choices).
    case value(SettingValue)
}

/// Everything a handler needs to validate and perform a command (plan §4.5): the window, the
/// tab, the location, the selection, the clicked target of a context menu, the modifier keys,
/// the surface and an optional payload.
///
/// Surfaces create contexts through ``CommandDispatcher`` (``CommandDispatcher/context(for:surface:)``
/// and friends) so every surface fills the same fields. The ``items`` a command acts on are the
/// clicked item (when it is not part of the selection, Windows semantics) or the normalized
/// selection (VIEWS-G235).
public struct CommandContext {
    /// The application model.
    public let app: AppModel
    /// The browser window, `nil` without one (Dock menu without windows, external requests).
    public var window: WindowModel?
    /// The tab the command acts in, `nil` without one.
    public var tab: TabModel?
    /// Where the command came from.
    public var surface: CommandSurface
    /// The kind of the context-menu target (`nil` outside context menus).
    public var targetKind: ContextMenuLayout.TargetKind?
    /// The clicked item of a context menu (a row, a tile, a navigation node's folder).
    public var clickedItem: FileItem?
    /// The clicked location of a node, breadcrumb segment, favourite or tab (context menus of
    /// chrome targets).
    public var clickedLocation: Location?
    /// The clicked tab (tab context menu, middle-click).
    public var clickedTabID: UUID?
    /// The items the command acts on (see the type's documentation).
    public var items: [FileItem]
    /// The modifier keys at invocation time.
    public var modifiers: CommandModifiers
    /// The payload of a dynamic child or a parameterized invocation.
    public var payload: CommandPayload?
    /// The focus scope of a key press (dispatch order, Appendix A §1.4).
    public var focus: KeyShortcut.Scope?
    /// The rectangle in window coordinates the command's UI anchors to (share pickers,
    /// popovers); `nil` = the surface's default.
    public var anchorRect: CGRect?
    /// The Option alternate of the menu item was chosen (CMD-192).
    public var isAlternate: Bool

    /// A context; use the builders of ``CommandDispatcher`` in surfaces.
    public init(app: AppModel, window: WindowModel? = nil, tab: TabModel? = nil, surface: CommandSurface = .programmatic,
                targetKind: ContextMenuLayout.TargetKind? = nil, clickedItem: FileItem? = nil, clickedLocation: Location? = nil,
                clickedTabID: UUID? = nil, items: [FileItem]? = nil, modifiers: CommandModifiers = [], payload: CommandPayload? = nil,
                focus: KeyShortcut.Scope? = nil, anchorRect: CGRect? = nil, isAlternate: Bool = false) {
        self.app = app
        self.window = window ?? tab?.window
        self.tab = tab ?? window?.activeTab
        self.surface = surface
        self.targetKind = targetKind
        self.clickedItem = clickedItem
        self.clickedLocation = clickedLocation
        self.clickedTabID = clickedTabID
        self.modifiers = modifiers
        self.payload = payload
        self.focus = focus
        self.anchorRect = anchorRect
        self.isAlternate = isAlternate
        if let items {
            self.items = items
        } else {
            self.items = Self.targetItems(tab: self.tab, clickedItem: clickedItem)
        }
    }

    /// The items a command acts on: the clicked item when it is not selected, else the
    /// normalized selection (VIEWS-G235).
    public static func targetItems(tab: TabModel?, clickedItem: FileItem?) -> [FileItem] {
        guard let tab else { return clickedItem.map { [$0] } ?? [] }
        if let clickedItem, !tab.selection.isSelected(clickedItem.id) { return [clickedItem] }
        return tab.selection.normalizedItems
    }

    // MARK: Derived facts

    /// The location the command acts in: the clicked location, else the tab's.
    public var location: Location? { clickedLocation ?? tab?.location }

    /// The tab's selection model.
    public var selection: SelectionModel? { tab?.selection }

    /// The number of items the command acts on.
    public var itemCount: Int { items.count }

    /// The file URLs of the items (virtual items have none).
    public var itemURLs: [URL] { items.filter { $0.kind != .virtual && !VirtualItems.isVirtual($0) }.map(\.url) }

    /// Whether the active location is the Trash (Trash bindings, Appendix A §3.4).
    public var isInTrash: Bool {
        if case .trash? = tab?.location { return true }
        return false
    }

    /// What the tab's location supports.
    public var capabilities: LocationCapabilities { tab?.capabilities ?? .none }

    /// The folder pastes, drops and new items go into: the clicked folder of "Paste Into Folder",
    /// else the location's paste destination (VIEWS-G235: the tab's root folder).
    public var destinationFolder: URL? {
        if let clickedItem, clickedItem.isFolderLike, clickedItem.kind != .package, targetKind == .folder || targetKind == .navigationFolder {
            // Virtual folder items (mounted shares) paste into the folder they lead to; device
            // folders and unmounted shares have none.
            if VirtualItems.isVirtual(clickedItem) { return VirtualItems.navigationLocation(of: clickedItem)?.folderURL }
            return clickedItem.url
        }
        return capabilities.pasteDestination
    }

    /// The dialog anchor of the context (a sheet on the window).
    public var dialogAnchor: DialogAnchor { .window(window?.id) }

    /// The operation origin for jobs started by the command (selection after paste, OPS-011).
    public func operationOrigin(selectsResults: Bool = true, renamesResult: Bool = false) -> OperationOrigin {
        OperationOrigin(windowID: window?.id, tabID: tab?.id, selectsResults: selectsResults, renamesResult: renamesResult)
    }

    /// The kind of the active location for menu conditions.
    public var locationKind: MenuLayout.LocationKind? { location.map(MenuLayout.LocationKind.init) }

    /// The facts the model knows about the items (``ItemFactsProvider``: configured editors, AI
    /// actions, a shared app, Applications and universal apps), the pasteboard, the undo history
    /// and the location, merged with the environment facts the app supplies
    /// (``CommandDispatcher/environmentFacts``). Pasteboard facts come from types only (OPS-012).
    public var facts: Set<MenuLayout.Fact> {
        var facts = CommandFacts.itemFacts(of: items)
        facts.formUnion(app.itemFacts.facts(for: items))
        if !(tab?.selection.isEmpty ?? true) { facts.insert(.hasSelection) }
        if app.clipboard.canPaste { facts.insert(.pasteboardHasFiles) }
        if app.clipboard.canPasteAsNewFile { facts.insert(.pasteboardHasTextOrImage) }
        if app.undo.canUndo { facts.insert(.canUndo) }
        if app.undo.canRedo { facts.insert(.canRedo) }
        // Search results and the lists of a disk space analysis offer Open File Location.
        if case .search? = tab?.location { facts.insert(.searchResult) }
        if tab?.storageView != nil { facts.insert(.searchResult) }
        // TAB-083: the command bar offers Copy →, Move → and Swap Sides beside a second folder.
        if let tab, tab.otherSide != nil {
            facts.insert(.twoFolders)
            if !tab.isLeadingSide { facts.insert(.otherSideIsLeading) }
        }
        // DEV-072: the "…" menu and the cloud root context menu offer iCloud Settings… or
        // Open <Provider> inside cloud folders.
        switch location?.folderURL.flatMap(app.cloudFolderKind(of:)) {
        case .iCloudDrive?: facts.insert(.inICloudDrive)
        case .providerDomain?: facts.insert(.inCloudProviderDomain)
        case nil: break
        }
        if app.settings[AppSettings.Keys.filesArchivesExtraExtractCommands] { facts.insert(.extraExtractCommands) }
        facts.formUnion(app.dispatcher.environmentFacts())
        return facts
    }

    /// The menu-bar condition context (facts, preset, location), the request of wp1c.
    public var menuContext: MenuLayout.Context {
        MenuLayout.Context(facts: facts, preset: app.settings[AppSettings.Keys.keyboardPreset], location: locationKind)
    }

    /// The context-menu target of a context-menu invocation (`nil` outside context menus).
    public var contextMenuTarget: ContextMenuLayout.Target? {
        guard let targetKind else { return nil }
        return ContextMenuLayout.Target(kind: targetKind, itemCount: max(1, itemCount), facts: facts, location: locationKind)
    }

    /// The command-bar context (§6.2 contextual groups).
    public var commandBarContext: CommandBarLayout.Context? {
        guard let locationKind else { return nil }
        return CommandBarLayout.Context(location: locationKind, facts: facts)
    }
}

/// Facts derived from items (menu conditions, context-menu kinds and command-bar groups).
public nonisolated enum CommandFacts {
    /// The facts that hold for `items`: types of any item (`image`, `audioOrVideo`, `font`,
    /// `script`, `package`), facts of every item (`allImages`, `allFolders`, `allFiles`) and item
    /// states (`cloudItem`, `brokenAlias`, alias target kinds, archives, disk images).
    public static func itemFacts(of items: [FileItem]) -> Set<MenuLayout.Fact> {
        guard !items.isEmpty else { return [] }
        var facts: Set<MenuLayout.Fact> = []
        var allImages = true
        var allFolders = true
        var allFiles = true
        for item in items {
            let type = item.contentType ?? UTType(filenameExtension: (item.name as NSString).pathExtension)
            let isImage = type?.conforms(to: .image) ?? false
            if isImage { facts.insert(.image) } else { allImages = false }
            if type?.conforms(to: .audiovisualContent) ?? false { facts.insert(.audioOrVideo) }
            if type?.conforms(to: .font) ?? false { facts.insert(.font) }
            if type?.conforms(to: .script) ?? false || type?.conforms(to: .shellScript) ?? false { facts.insert(.script) }
            if item.kind == .package { facts.insert(.package) }
            if item.isFolderLike && item.kind != .package { allFiles = false } else { allFolders = false }
            if item.cloudStatus != nil { facts.insert(.cloudItem) }
            if item.kind == .alias || item.kind == .symlink {
                if item.linkTarget == nil {
                    facts.insert(.brokenAlias)
                } else if item.flags.contains(.linkTargetIsDirectory) {
                    facts.insert(.aliasTargetIsFolder)
                } else {
                    facts.insert(.aliasTargetIsFile)
                }
            }
            if ArchiveFormat(fileName: item.name) != nil, !item.isFolderLike { facts.insert(.archiveSelected) }
            // Every format Mount opens (CMD-282): toast, vhd and vhdx too.
            if OpenIntentResolver.diskImageExtensions.contains((item.name as NSString).pathExtension.lowercased()) {
                facts.insert(.diskImagesSelected)
            }
            if item.kind == .volume { facts.insert(.ejectableVolumesSelected) }
        }
        if items.count == 1, items[0].kind == .volume { facts.insert(.driveSelected) }
        if allImages { facts.insert(.allImages) }
        if allFolders { facts.insert(.allFolders) }
        if allFiles { facts.insert(.allFiles) }
        return facts
    }
}
