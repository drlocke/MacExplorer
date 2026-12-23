import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// Everything the layouts and controllers of one tab's content area share: the tab, the app, the
/// injected environment, the formatters of the current settings and the shared controllers. The
/// ``BrowserViewController`` creates one per tab view; layouts receive it when they attach, so a
/// new layout (icon grid, List, Tiles, Content) reuses selection, type-ahead, rename, menus,
/// drag and drop, info tips and key routing unchanged.
@MainActor
final class BrowserContext {
    /// The tab.
    let tab: TabModel
    /// The shared UI services.
    let environment: BrowserEnvironment
    /// The view controller hosting the layouts.
    weak var host: BrowserViewController?

    /// The app.
    var app: AppModel { tab.app }

    /// Click and keyboard selection (VIEW-180 … VIEW-186).
    private(set) lazy var selection = SelectionController(context: self)
    /// Type-ahead (NAV-093).
    private(set) lazy var typeSelect = TypeSelectController(context: self)
    /// Inline rename (OPS-083 … OPS-085).
    private(set) lazy var rename = InlineRenameController(context: self)
    /// Item, background and header context menus (VIEW-192).
    private(set) lazy var menus = ItemContextMenuController(context: self)
    /// Drags that start in the view (OPS-034 … OPS-037).
    private(set) lazy var dragSource = DragSourceController(context: self)
    /// Drops onto the view (OPS-026, OPS-031, VIEW-145).
    private(set) lazy var dropTarget = DropTargetController(context: self)
    /// Info tips (VIEW-170 … VIEW-173).
    private(set) lazy var infoTips = InfoTipController(context: self)
    /// The chart, colours and marks of a disk space analysis (DEV-206 … DEV-209).
    private(set) lazy var storagePage = StoragePageController(context: self)
    /// Key routing (MENUS-G9, MENUS-G11, CMD-349, CMD-366).
    private(set) lazy var keys = KeyInputRouting(context: self)

    /// A context for a tab.
    init(tab: TabModel, environment: BrowserEnvironment) {
        self.tab = tab
        self.environment = environment
    }

    /// The item surface of the active layout.
    var surface: (any ItemSurface)? { host?.activeSurface }

    private var virtualProviders: [ObjectIdentifier?: VirtualItemImageProvider] = [:]
    /// Holds the tab's thumbnail requests while the tab is not in the foreground (TABS-G12);
    /// every image provider of the context passes it.
    let thumbnailGate = ThumbnailGate()
    /// The hit highlighter of the current query (``hitHighlighter``).
    var cachedHighlighter: (key: HighlighterKey, highlighter: HitHighlighter?)?
    /// The Spotlight coverage of the tag view shown (SEARCH-G015), `nil` elsewhere and until read.
    var tagCoverage: TagViewCoverage?

    /// The image provider of the item views: the environment's (or `base`) with the SF Symbol
    /// icons of virtual items on top (hosts, shares, libraries, tags, devices). One instance
    /// per base, so the icon views keep their layers.
    func imageProvider(over base: (any ItemImageProviding)?) -> VirtualItemImageProvider {
        let key = base.map { ObjectIdentifier($0) }
        if let cached = virtualProviders[key], cached.base === base { return cached }
        if virtualProviders.count > 8 { virtualProviders.removeAll() }
        let devices = app.devices
        let provider = VirtualItemImageProvider(base: base, gate: thumbnailGate) { [weak devices] item in
            await devices?.thumbnail(of: item)
        }
        virtualProviders[key] = provider
        return provider
    }

    /// The folder picture of a folder (Properties ▸ Customize, PANE-139): the picture stored in
    /// the folder's view settings, `nil` without one.
    var folderPictureLookup: FolderPreviewImageProvider.FolderPictureLookup {
        let app = self.app
        return { folder in await Self.folderPicture(of: folder, app: app) }
    }

    /// The stored folder picture of `folder` (its path; the composer reads the file).
    static func folderPicture(of folder: URL, app: AppModel) async -> URL? {
        let location = Location.folder(folder)
        let resolved = await app.viewSettingsService.resolve(location, capabilities: LocationCapabilities(), children: nil,
                                                             volumeClass: app.volumeClass(for: location), isCloudFolder: app.isCloudFolder(folder))
        guard let picture = resolved.settings.folderPicture, !picture.path.isEmpty else { return nil }
        if picture.path.hasPrefix("~") {
            return URL(filePath: app.homeDirectory.path(percentEncoded: false) + String(picture.path.dropFirst()))
        }
        return URL(filePath: picture.path)
    }

    /// The image provider over the environment's provider (Details, Home, Gallery).
    var imageProvider: VirtualItemImageProvider { imageProvider(over: environment.imageProvider) }

    // MARK: Settings

    /// The app settings.
    var settings: AppSettings { app.settings }

    /// A setting value.
    func setting<Value>(_ key: SettingKey<Value>) -> Value { app.settings[key] }

    /// Names as displayed (extension hiding, VIEW-108).
    var nameFormatter: DisplayNameFormatter {
        DisplayNameFormatter(showsExtensions: setting(AppSettings.Keys.viewShowFileNameExtensions))
    }

    /// The formatter of column values (Appendix C §C.4, D-02, D-22).
    var valueFormatter: ValueFormatter {
        ValueFormatter(options: ValueFormatter.Options(
            sizeUnits: setting(AppSettings.Keys.viewSizeUnits),
            sizeColumnFormat: setting(AppSettings.Keys.viewSizeColumnFormat),
            dateFormat: setting(AppSettings.Keys.viewDateFormat),
            locale: LocalizationOverride.formattingLocale
        ))
    }

    /// The context of computed property values (home abbreviation of paths).
    var valueContext: PropertyValueContext { PropertyValueContext(homeDirectory: app.homeDirectory) }

    /// The speech context of an item (A11Y-G002, A11Y-G019).
    func speechContext(for item: FileItem) -> ItemSpeechFormatter.Context {
        ItemSpeechFormatter.Context(
            isCut: app.clipboard.isCut(item),
            isLinkBroken: (item.kind == .alias || item.kind == .symlink) && item.linkTarget == nil,
            speaksExtensions: setting(AppSettings.Keys.viewShowFileNameExtensions),
            nameFormatter: nameFormatter,
            sizeUnits: setting(AppSettings.Keys.viewSizeUnits),
            dateFormat: setting(AppSettings.Keys.viewDateFormat),
            locale: LocalizationOverride.formattingLocale
        )
    }

    /// Whether hidden items are shown (hidden items are ghosted, VIEW-140).
    var showsHiddenItems: Bool { setting(AppSettings.Keys.viewShowHiddenItems) }

    /// Whether an item is drawn as cut (VIEW-141).
    func isCut(_ item: FileItem) -> Bool { app.clipboard.isCut(item) }

    /// The progress of an item still being written: by another app (MAC-G051) or by one of
    /// MacExplorer's transfers (OPS-G005); `nil` for every other item.
    func progress(of item: FileItem) -> ItemProgressPresentation? { ItemProgressPresentation.of(item, in: tab) }

    /// The partial-copy badges of the folders shown last, by item (OPS-G012). The view fills
    /// them from the Model's answers (read off the main actor, ``BrowserViewController``), so a
    /// folder keeps its badge while the Model reads its marker again.
    var partialCopyLabels: [ItemID: String] = [:]

    /// The partial-copy badge of a folder ("Partial copy" / „Unvollständige Kopie“, "Partial
    /// copy (Finder)", OPS-G012); `nil` for complete folders, other items and folders not read yet.
    func partialCopyLabel(of item: FileItem) -> String? {
        guard Self.mayBePartialCopy(item) else { return nil }
        return partialCopyLabels[item.id]
    }

    /// Only folders carry the partial-copy marker of an interrupted copy.
    static func mayBePartialCopy(_ item: FileItem) -> Bool {
        item.kind == .folder && item.url.isFileURL
    }

    /// Cancels another app's progress for an item (its (x) button, MAC-G051).
    func cancelForeignProgress(of item: FileItem) {
        app.foreignProgress.cancel(item)
    }

    /// Whether the location is the Trash.
    var isInTrash: Bool {
        if case .trash = tab.location { return true }
        return false
    }

    // MARK: Commands

    /// The context of a command invoked from this tab's content area.
    func commandContext(surface: CommandSurface, modifiers: CommandModifiers = [], payload: CommandPayload? = nil,
                        focus: KeyShortcut.Scope? = .itemList) -> CommandContext {
        CommandContext(app: app, window: tab.window, tab: tab, surface: surface, modifiers: modifiers, payload: payload, focus: focus)
    }

    /// Performs a command through the dispatcher; when no handler is registered (the command
    /// area is not installed, tests) `fallback` implements the view's part of it.
    @discardableResult
    func perform(_ command: CommandID, surface: CommandSurface = .keyboard, modifiers: CommandModifiers = [], payload: CommandPayload? = nil,
                 fallback: (@MainActor () async -> Void)? = nil) async -> CommandResult {
        let context = commandContext(surface: surface, modifiers: modifiers, payload: payload)
        let result = await app.dispatcher.perform(command, in: context)
        if result == .unhandled, let fallback { await fallback() }
        return result
    }

    /// Starts a command without waiting for it (key and mouse handlers).
    func send(_ command: CommandID, surface: CommandSurface = .keyboard, modifiers: CommandModifiers = [], payload: CommandPayload? = nil,
              fallback: (@MainActor () async -> Void)? = nil) {
        Task { await self.perform(command, surface: surface, modifiers: modifiers, payload: payload, fallback: fallback) }
    }

    /// The context of a command run by a control of the content area itself (page headers,
    /// info bars, empty-state buttons): surface `.pane`, optionally aimed at a location or item.
    func paneContext(_ command: CommandID, targetKind: ContextMenuLayout.TargetKind? = nil, clickedItem: FileItem? = nil,
                     clickedLocation: Location? = nil, items: [FileItem]? = nil, payload: CommandPayload? = nil) -> CommandContext {
        CommandContext(app: app, window: tab.window, tab: tab, surface: .pane, targetKind: targetKind, clickedItem: clickedItem,
                       clickedLocation: clickedLocation, items: items, payload: payload)
    }

    /// Whether a pane control's command is enabled (disabled buttons stay visible, A11Y-G121).
    func isPaneCommandEnabled(_ command: CommandID, clickedLocation: Location? = nil, clickedItem: FileItem? = nil, items: [FileItem]? = nil) -> Bool {
        app.dispatcher.isEnabled(command, in: paneContext(command, clickedItem: clickedItem, clickedLocation: clickedLocation, items: items))
    }

    /// Runs a pane control's command.
    func sendPaneCommand(_ command: CommandID, clickedLocation: Location? = nil, clickedItem: FileItem? = nil, items: [FileItem]? = nil,
                         payload: CommandPayload? = nil) {
        let invocation = paneContext(command, clickedItem: clickedItem, clickedLocation: clickedLocation, items: items, payload: payload)
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(command, in: invocation) }
    }

    /// The dialog anchor of the tab's window.
    var dialogAnchor: DialogAnchor { .window(tab.window?.id) }

    /// Whether an item's cloud badge shows (DEV-063): always with "Always show availability
    /// status" (`navigation.pane.alwaysShowAvailabilityStatus`, default on); otherwise the
    /// available states (downloaded, always available) only while the pointer is over the item,
    /// and every state that needs attention (cloud only, syncing, paused, error, excluded) always.
    func showsCloudBadge(for item: FileItem, isHovered: Bool) -> Bool {
        guard let status = item.cloudStatus else { return true }
        if isHovered || setting(AppSettings.Keys.navigationPaneAlwaysShowAvailabilityStatus) { return true }
        switch status {
        case .downloaded, .pinned: return false
        default: return true
        }
    }

    /// The value of the item container while search results are shown: "23 results" /
    /// „23 Ergebnisse“ (A11Y-G023), `nil` outside searches.
    var searchResultsAccessibilityValue: String? {
        guard case .search = tab.location else { return nil }
        return SearchAnnouncements.resultsText(count: tab.contents.counts.visible)
    }

    /// Posts an accessibility notification of an element of the content area (and reports it to
    /// the environment's observer).
    func postAccessibilityNotification(_ notification: NSAccessibility.Notification, for element: AnyObject, posts: Bool = true) {
        if posts { NSAccessibility.post(element: element, notification: notification) }
        environment.accessibilityNotificationObserver?(element, notification)
    }

    /// Posts a VoiceOver announcement scoped to this tab.
    func announce(_ text: String, category: AnnouncementCategory = .navigation, priority: AnnouncementPriority = .medium, key: String? = nil) {
        guard let window = tab.window else {
            app.announcements.announce(Announcement(category: category, key: key ?? tab.id.uuidString, text: text, priority: priority))
            return
        }
        app.announcements.announce(Announcement(category: category, key: key ?? tab.id.uuidString, text: text, priority: priority,
                                                scope: .tab(windowID: window.id, tabID: tab.id)))
    }
}
