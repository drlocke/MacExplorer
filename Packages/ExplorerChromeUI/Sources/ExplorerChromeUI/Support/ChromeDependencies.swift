import AppKit
import CoreGraphics
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import Observation
import UniformTypeIdentifiers

// MARK: - Location icons (TAB-020, NAV-011, NAV-012)

/// Where the chrome gets location icons from: tabs, the address bar's location icon, the
/// breadcrumb menus, the history menus and the suggestion lists. Production uses
/// ``IconServiceLocationIcons`` over ExplorerPreview's `IconService`; tests inject a fake.
public protocol LocationIconProviding: AnyObject {
    /// An icon that needs no file access (an SF Symbol of a virtual location, a tag dot, the
    /// generic folder icon), shown at once and while the real icon loads.
    func immediateIcon(for location: Location, pointSize: CGFloat) -> NSImage
    /// The own icon of a folder (custom and special-folder icons, volume icons), loaded off the
    /// main actor; `badges` adds overlays such as the "not connected" badge.
    func folderIcon(for url: URL, pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) async -> NSImage?
    /// The icon of an item in a menu or suggestion row: the type icon for files, the folder
    /// icon for folders.
    func itemIcon(for url: URL, isFolder: Bool, pointSize: CGFloat, appearance: NSAppearance) async -> NSImage?
    /// The generic folder icon with badges, drawn without file access: restored tabs that have
    /// not started and "Not connected" tabs (TABS-G14, TAB-070). `nil` falls back to
    /// ``immediateIcon(for:pointSize:)`` without badges. Default: `nil`.
    func placeholderFolderIcon(pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) -> NSImage?
}

public extension LocationIconProviding {
    func placeholderFolderIcon(pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) -> NSImage? { nil }
}

/// The production icon provider on ExplorerPreview's `IconService`.
public final class IconServiceLocationIcons: LocationIconProviding {
    /// The icon service (shared with the item views).
    public let iconService: IconService

    /// A provider.
    public init(iconService: IconService) {
        self.iconService = iconService
    }

    public func immediateIcon(for location: Location, pointSize: CGFloat) -> NSImage {
        LocationSymbols.immediateIcon(for: location, pointSize: pointSize) {
            self.iconService.typeIcon(for: .folder, pointSize: pointSize, scale: 2, appearance: .light)?.makeNSImage()
        }
    }

    public func folderIcon(for url: URL, pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) async -> NSImage? {
        let service = iconService
        let iconAppearance = IconAppearance(appearance)
        let image = await service.locationIcon(for: url, pointSize: pointSize, scale: 2, appearance: iconAppearance, overlays: badges)
        return image?.makeNSImage()
    }

    public func placeholderFolderIcon(pointSize: CGFloat, appearance: NSAppearance, badges: [IconBadge]) -> NSImage? {
        iconService.typeIcon(for: .folder, pointSize: pointSize, scale: 2, appearance: IconAppearance(appearance), badges: badges)?.makeNSImage()
    }

    public func itemIcon(for url: URL, isFolder: Bool, pointSize: CGFloat, appearance: NSAppearance) async -> NSImage? {
        let service = iconService
        let iconAppearance = IconAppearance(appearance)
        if isFolder {
            return await service.locationIcon(for: url, pointSize: pointSize, scale: 2, appearance: iconAppearance)?.makeNSImage()
        }
        let type = UTType(filenameExtension: url.pathExtension) ?? .data
        return service.typeIcon(for: type, pointSize: pointSize, scale: 2, appearance: iconAppearance)?.makeNSImage()
    }
}

/// The symbol icons of virtual locations (TAB-020, SEARCH-G012).
public enum LocationSymbols {
    /// The icon shown without file access: the location's SF Symbol, a tag's colour dot (the
    /// `tag` symbol for colourless tags), or the folder placeholder.
    public static func immediateIcon(for location: Location, pointSize: CGFloat, folderPlaceholder: () -> NSImage?) -> NSImage {
        switch location {
        case .tag(let tag):
            guard let color = tag.color.systemColor, tag.color != .none else { return symbol("tag", pointSize: pointSize) }
            return NSImage.chromeDot(color: color, diameter: 12, canvas: pointSize)
        case .search(let request):
            if case .tag(let tag) = request.scope, let color = tag.color.systemColor, tag.color != .none {
                return NSImage.chromeDot(color: color, diameter: 12, canvas: pointSize)
            }
            return symbol("magnifyingglass", pointSize: pointSize)
        case .device:
            return symbol("camera", pointSize: pointSize)
        default:
            if let name = location.symbolName { return symbol(name, pointSize: pointSize) }
            return folderPlaceholder() ?? symbol("folder", pointSize: pointSize)
        }
    }

    /// The SF Symbol a location shows without file access, as ``immediateIcon(for:pointSize:folderPlaceholder:)``
    /// draws it (`nil` for folders and for the colour dot of a coloured tag).
    public static func symbolName(for location: Location) -> String? {
        switch location {
        case .tag(let tag):
            tag.color.systemColor == nil || tag.color == .none ? "tag" : nil
        case .search(let request):
            if case .tag(let tag) = request.scope, tag.color.systemColor != nil, tag.color != .none { nil } else { "magnifyingglass" }
        case .device: "camera"
        default: location.symbolName
        }
    }

    /// A symbol that replaces the location's own while its state needs it: the Trash shows
    /// `trash.fill` while it holds items (TAB-020, DEV-103); `nil` keeps the location's icon.
    public static func symbolOverride(for location: Location, trashIsEmpty: Bool) -> String? {
        location == .trash && !trashIsEmpty ? "trash.fill" : nil
    }

    /// Whether the location's icon is the folder's own icon (loaded through `IconService`).
    public static func usesFolderIcon(_ location: Location) -> Bool {
        switch location {
        case .folder, .special, .archive: true
        default: false
        }
    }

    /// The folder whose icon a location shows (Applications for the union folder).
    public static func iconURL(for location: Location) -> URL? {
        switch location {
        case .folder(let url): url
        case .special(.applications): URL(filePath: "/Applications", directoryHint: .isDirectory)
        case .special(.utilities): URL(filePath: "/Applications/Utilities", directoryHint: .isDirectory)
        case .archive(let url, _): url
        default: nil
        }
    }

    static func symbol(_ name: String, pointSize: CGFloat) -> NSImage {
        let image = SymbolCatalog.image(name, pointSize: pointSize * 0.8)
        image.isTemplate = true
        return image
    }
}

// MARK: - Screens (TAB-053, TABS-G2)

/// The screens as display-independent snapshots (`WindowPlacer.ScreenSnapshot`). Production reads
/// `NSScreen`; tests inject fixed arrangements.
public protocol ScreenProviding: AnyObject {
    /// Every screen, the primary one included.
    var screens: [WindowPlacer.ScreenSnapshot] { get }
    /// The snapshot of an AppKit screen.
    func snapshot(of screen: NSScreen) -> WindowPlacer.ScreenSnapshot?
    /// The screen under the pointer.
    var pointerScreenUUID: String? { get }
    /// "Displays have separate Spaces" (`NSScreen.screensHaveSeparateSpaces`, TABS-G8): with it
    /// off a window may straddle displays, so placements count its title band across them.
    var screensHaveSeparateSpaces: Bool { get }
}

public extension ScreenProviding {
    /// The system setting (providers with fixed arrangements override it).
    var screensHaveSeparateSpaces: Bool { NSScreen.screensHaveSeparateSpaces }
}

/// The screens of the system.
public final class SystemScreens: ScreenProviding {
    /// The system screens.
    public init() {}

    public var screens: [WindowPlacer.ScreenSnapshot] { NSScreen.screens.compactMap(snapshot(of:)) }

    public func snapshot(of screen: NSScreen) -> WindowPlacer.ScreenSnapshot? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        let displayID = CGDirectDisplayID(number.uint32Value)
        let uuid: String
        if let cfUUID = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(), let text = CFUUIDCreateString(nil, cfUUID) as String? {
            uuid = text
        } else {
            uuid = "display-\(displayID)"
        }
        let insets = screen.safeAreaInsets
        return WindowPlacer.ScreenSnapshot(
            uuid: uuid, name: screen.localizedName, frame: WindowPlacer.Rect(screen.frame), visibleFrame: WindowPlacer.Rect(screen.visibleFrame),
            safeAreaInsets: .init(top: insets.top, left: insets.left, bottom: insets.bottom, right: insets.right),
            backingScale: screen.backingScaleFactor, isPrimary: screen == NSScreen.screens.first
        )
    }

    public var pointerScreenUUID: String? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(point) }.flatMap(snapshot(of:))?.uuid
    }

    public var screensHaveSeparateSpaces: Bool { NSScreen.screensHaveSeparateSpaces }
}

extension WindowPlacer.Rect {
    /// A rectangle from an AppKit rectangle (global, bottom-left origin).
    init(_ rect: NSRect) {
        self.init(origin: WindowPlacer.Point(x: rect.minX, y: rect.minY), size: WindowPlacer.Size(width: rect.width, height: rect.height))
    }

    /// The AppKit rectangle.
    var cgRect: NSRect { NSRect(x: origin.x, y: origin.y, width: size.width, height: size.height) }
}

// MARK: - Title-bar double-click (TAB-026, D-18)

/// What a double-click on empty title-bar space does (System Settings ▸ Desktop & Dock).
public nonisolated enum TitleBarDoubleClickAction: String, Hashable, Sendable {
    /// Zoom (fill) the window.
    case zoom
    /// Minimize the window into the Dock.
    case minimize
    /// Nothing.
    case none

    /// The action of the stored `AppleActionOnDoubleClick` value: "Minimize" minimizes, "None"
    /// does nothing, anything else ("Maximize", "Fill", missing) zooms (TAB-026). The legacy
    /// `AppleMiniaturizeOnDoubleClick` switch is honoured when the new key is missing.
    public init(storedValue: String?, legacyMinimize: Bool? = nil) {
        switch storedValue?.lowercased() {
        case "minimize": self = .minimize
        case "none": self = .none
        case nil: self = legacyMinimize == true ? .minimize : .zoom
        default: self = .zoom
        }
    }
}

/// Reads the system title-bar double-click action (injectable for tests).
public protocol TitleBarActionReading: AnyObject {
    /// The current action.
    func doubleClickAction() -> TitleBarDoubleClickAction
}

/// Reads `AppleActionOnDoubleClick` from the global domain (never writes it).
public final class SystemTitleBarActionReader: TitleBarActionReading {
    /// A reader.
    public init() {}

    public func doubleClickAction() -> TitleBarDoubleClickAction {
        let defaults = UserDefaults.standard
        let legacy = defaults.object(forKey: "AppleMiniaturizeOnDoubleClick") as? Bool
        return TitleBarDoubleClickAction(storedValue: defaults.string(forKey: "AppleActionOnDoubleClick"), legacyMinimize: legacy)
    }
}

// MARK: - Search suggestions (SRCH-088, SEARCH-G017)

/// A file or folder suggested while typing in the search field (SRCH-088).
public nonisolated struct SearchFileSuggestion: Hashable, Sendable {
    /// The item.
    public var url: URL
    /// The display name.
    public var displayName: String
    /// The parent folder as shown in the row.
    public var parentPath: String
    /// Whether the item is a folder (it navigates instead of opening).
    public var isFolder: Bool
    /// The matched range of the display name, highlighted in the row.
    public var matchedRange: Range<String.Index>?

    /// A suggestion.
    public init(url: URL, displayName: String, parentPath: String, isFolder: Bool, matchedRange: Range<String.Index>? = nil) {
        self.url = url
        self.displayName = displayName
        self.parentPath = parentPath
        self.isFolder = isFolder
        self.matchedRange = matchedRange
    }
}

/// A tag suggested while typing in the search field (SEARCH-G017).
public nonisolated struct SearchTagSuggestion: Hashable, Sendable {
    /// The tag in registry spelling.
    public var tag: TagRef
    /// The number of items with the tag, when known.
    public var count: Int?

    /// A suggestion.
    public init(tag: TagRef, count: Int? = nil) {
        self.tag = tag
        self.count = count
    }
}

/// A value of a property offered after `<keyword>:` in the search field (SRCH-064): `tags:`,
/// `author:`, `type:` and the other text properties list the values of the scope with counts.
public nonisolated struct SearchValueSuggestion: Hashable, Sendable {
    /// The value as displayed and inserted (quoted when it contains spaces).
    public var value: String
    /// The number of items with the value, when known.
    public var count: Int?

    /// A suggestion.
    public init(value: String, count: Int? = nil) {
        self.value = value
        self.count = count
    }
}

/// The file and tag suggestions of the search field. The app adapts ExplorerSearch's
/// `SuggestionProvider` (Spotlight value lists, recently used files); without a provider the
/// field suggests tags from the tag registry (without counts) and no files.
public protocol SearchSuggestionProviding: AnyObject {
    /// Up to 8 files and folders of the tab's scope matching `text` (SRCH-088).
    func fileSuggestions(for text: String, in tab: TabModel) async -> [SearchFileSuggestion]
    /// Up to 5 tags whose name or colour name starts with `text` (SEARCH-G017).
    func tagSuggestions(for text: String) async -> [SearchTagSuggestion]
    /// The values of a text property in the tab's scope with their counts, most frequent first
    /// (SRCH-064: Spotlight value lists of `kMDItemUserTags`, `kMDItemAuthors`, `kMDItemKind` in
    /// indexed scopes). `nil` lets the field count the values of the tab's items. Default: `nil`.
    func valueSuggestions(for key: PropertyKey, in tab: TabModel) async -> [SearchValueSuggestion]?
}

public extension SearchSuggestionProviding {
    func valueSuggestions(for key: PropertyKey, in tab: TabModel) async -> [SearchValueSuggestion]? { nil }
}

// MARK: - Address resolutions the model does not perform (NAV-046 … NAV-049)

/// Performs an address-bar resolution the model returns as `needsHandler` (terminal commands,
/// program launches with arguments, URLs, mounts, System Settings, AirDrop); ExplorerCommands
/// provides it through the app. Returns whether it was performed.
public typealias AddressResolutionHandler = @MainActor (AddressResolution, TabModel, CommandModifiers) async -> Bool

// MARK: - Event state (tests replace it)

/// The global input state the chrome reads while tracking the pointer.
public protocol ChromeEventState: AnyObject {
    /// `NSEvent.pressedMouseButtons`.
    var pressedMouseButtons: Int { get }
    /// `NSEvent.modifierFlags`.
    var modifierFlags: NSEvent.ModifierFlags { get }
    /// `NSEvent.mouseLocation` (screen coordinates).
    var mouseLocation: NSPoint { get }
}

/// The system input state.
public final class SystemEventState: ChromeEventState {
    /// The system state.
    public init() {}
    public var pressedMouseButtons: Int { NSEvent.pressedMouseButtons }
    public var modifierFlags: NSEvent.ModifierFlags { NSEvent.modifierFlags }
    public var mouseLocation: NSPoint { NSEvent.mouseLocation }
}

// MARK: - Folder sizes (PANE-077, PANE-102, D-48)

/// One step of a folder size calculation.
public nonisolated struct FolderSizeProgress: Hashable, Sendable {
    /// The logical size counted so far (D-03).
    public var logicalSize: Int64
    /// The files counted so far.
    public var fileCount: Int
    /// The subfolders counted so far.
    public var folderCount: Int
    /// Whether the walk finished.
    public var isComplete: Bool
    /// Whether some subfolders could not be read.
    public var hasUnreadableItems: Bool

    /// A progress value.
    public init(logicalSize: Int64, fileCount: Int, folderCount: Int, isComplete: Bool, hasUnreadableItems: Bool = false) {
        self.logicalSize = logicalSize
        self.fileCount = fileCount
        self.folderCount = folderCount
        self.isComplete = isComplete
        self.hasUnreadableItems = hasUnreadableItems
    }
}

/// Computes folder and package sizes off the main actor (ExplorerFileSystem's
/// `FolderSizeCalculator` in production, hard links counted once). Ending the iteration of the
/// stream cancels the walk.
public protocol FolderSizeProviding: AnyObject {
    /// Progressive sizes of a folder, ending with a complete value.
    func sizes(of folder: URL) -> AsyncStream<FolderSizeProgress>
}

// MARK: - Git (DEV-124, DEV-126)

/// The Git state of the repository that contains a folder.
public nonisolated struct GitSummary: Hashable, Sendable {
    /// Added, modified and deleted counts of one area (index or working tree).
    public struct Changes: Hashable, Sendable {
        public var added: Int
        public var modified: Int
        public var deleted: Int

        /// Counts.
        public init(added: Int = 0, modified: Int = 0, deleted: Int = 0) {
            self.added = added
            self.modified = modified
            self.deleted = deleted
        }
    }

    /// The branch ("main"), `nil` for a detached head.
    public var branch: String?
    /// The upstream branch ("origin/main").
    public var upstream: String?
    /// Commits ahead of the upstream.
    public var ahead: Int
    /// Commits behind the upstream.
    public var behind: Int
    /// Staged changes.
    public var index: Changes
    /// Unstaged changes (untracked files count as added).
    public var workingTree: Changes
    /// The last commit's subject.
    public var lastCommitMessage: String?
    /// The last commit's author.
    public var lastCommitAuthor: String?
    /// The last commit's date.
    public var lastCommitDate: Date?
    /// The changed items directly inside the folder (the status-bar summary selects them).
    public var changedItems: [URL]
    /// The status call timed out (DEV-127: 2 s).
    public var isTimedOut: Bool

    /// A summary.
    public init(branch: String?, upstream: String? = nil, ahead: Int = 0, behind: Int = 0, index: Changes = Changes(), workingTree: Changes = Changes(),
                lastCommitMessage: String? = nil, lastCommitAuthor: String? = nil, lastCommitDate: Date? = nil, changedItems: [URL] = [],
                isTimedOut: Bool = false) {
        self.branch = branch
        self.upstream = upstream
        self.ahead = ahead
        self.behind = behind
        self.index = index
        self.workingTree = workingTree
        self.lastCommitMessage = lastCommitMessage
        self.lastCommitAuthor = lastCommitAuthor
        self.lastCommitDate = lastCommitDate
        self.changedItems = changedItems
        self.isTimedOut = isTimedOut
    }

    /// A summary that reports a timed-out status call.
    public static let timedOut = GitSummary(branch: nil, isTimedOut: true)
}

/// The Git summaries of folders (ExplorerSystem's `GitStatusService` in production, only inside
/// listed or detected repositories and while `integrations.git.showStatus` is on).
public protocol GitSummaryProviding: AnyObject {
    /// The summary of the repository containing `folder`, `nil` outside repositories.
    func summary(for folder: URL) async -> GitSummary?
    /// Yields whenever the repository that contains `folder` changes (DEV-127: ExplorerSystem's
    /// `GitStatusService.changes()` filtered to that repository); the status bar and the details
    /// pane query the summary again. Ending the iteration ends the subscription. Default: a
    /// stream that never yields.
    func changes(for folder: URL) -> AsyncStream<Void>
}

public extension GitSummaryProviding {
    func changes(for folder: URL) -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }
}

// MARK: - Network sharing (PANE-016, PANE-074)

/// A folder this Mac shares over SMB.
public nonisolated struct NetworkSharedFolder: Hashable, Sendable {
    /// The shared folder's path.
    public var path: String
    /// The share name clients see.
    public var name: String

    /// A shared folder.
    public init(path: String, name: String) {
        self.path = path
        self.name = name
    }

    /// The comparison key of a folder path: normalized lexically (no file access), without a
    /// trailing slash, `/private/var|tmp|etc` read as `/var|tmp|etc`.
    public static func key(_ path: String) -> String {
        let normalized = Location.normalizedPath(path)
        for root in ["/private/var", "/private/tmp", "/private/etc"] where Location.path(normalized, isInside: root) {
            return String(normalized.dropFirst("/private".count))
        }
        return normalized
    }
}

/// The folders this Mac shares over SMB (ExplorerSystem's `FileSharingService.sharePoints()`
/// filtered to SMB share points in production; the service caches `sharing -l`). Read off the
/// main actor; the navigation pane badges these folders and the details pane names their share.
public protocol NetworkSharingProviding: AnyObject {
    /// The SMB share points of this Mac.
    func sharedFolders() async -> [NetworkSharedFolder]
}

// MARK: - Dependencies

/// Everything the chrome of a window needs besides the app model, injected by the composition
/// root (the app) and by tests.
///
/// One instance may be shared by every window of the app.
@MainActor
public final class ChromeDependencies {
    /// The accessibility environment (Reduce Motion/Transparency, Increase Contrast, Full
    /// Keyboard Access, Show Borders).
    public let environment: AccessibilityEnvironment
    /// Location icons.
    public let icons: any LocationIconProviding
    /// The screens (placement).
    public let screens: any ScreenProviding
    /// The title-bar double-click action (TAB-026).
    public let titleBarActions: any TitleBarActionReading
    /// Shows menus (production: AppKit; tests record).
    public var menuPopper: any ContextMenuPresenter.MenuPopping
    /// The F-key preference ("fn F4" in tooltips).
    public var functionKeys: KeyEquivalentFormatter
    /// File and tag suggestions of the search field.
    public var searchSuggestions: (any SearchSuggestionProviding)?
    /// Address resolutions outside the model (ExplorerCommands).
    public var addressResolutionHandler: AddressResolutionHandler?
    /// The dynamic sections of the chrome's context menus (Share ▸, Tags, Send To ▸, Open With ▸,
    /// Services ▸ and Quick Actions ▸ of navigation-pane folders): the app installs the same
    /// providers as BrowserUI's `BrowserEnvironment.contextMenuSections`. The chrome adds its own
    /// sections (tag colours, command-bar label modes) on top.
    public var contextMenuSections = ContextMenuDynamicSections()
    /// The global input state.
    public var events: any ChromeEventState
    /// The entries of dynamic sections in the command bar's ▾ menus and the search field's
    /// Search Options menu (New ▸ templates, Sort ▾ columns, Filter ▾ kinds, collections, the
    /// refine lists; ExplorerCommands' `DynamicCommandMenus`).
    public var commandMenuEntries: ChromeMenuEntryProvider?
    /// The app's text scale (the navigation pane rows grow with it, A11Y-G082).
    public var textScale: TextScale?
    /// Icons and thumbnails of the details pane (`PreviewImageProvider`).
    public var imageProvider: (any ItemImageProviding)?
    /// Creates the preview pane (the app passes ExplorerPreview's standard registry).
    public var previewPaneFactory: (@MainActor () -> PreviewPaneViewController)?
    /// Folder and package sizes (details pane, status-bar selection size).
    public var folderSizes: (any FolderSizeProviding)?
    /// Git summaries (status bar, details pane).
    public var gitSummaries: (any GitSummaryProviding)?
    /// The folders shared over SMB from this Mac (navigation-pane badge, details-pane sharing
    /// line); `nil` shows no network sharing.
    public var networkSharing: (any NetworkSharingProviding)?
    /// Whether the Trash is empty (the `trash` / `trash.fill` icon of Trash tabs and the
    /// address bar, TAB-020): the app's Trash model; tests script it.
    public var trashIsEmpty: @MainActor (AppModel) -> Bool = { $0.trash.isEmpty }
    /// Forwards Quick Look (Space, the details pane's Quick Look button) to the window's
    /// active browser view; the window controller's `PreviewControlling` conformance uses it.
    public var quickLook: (@MainActor (WindowModel) -> (any PreviewControlling)?)?
    /// The system Quick Look panel the navigation pane controls for its focused row (MAC-G001;
    /// tests inject a fake).
    public var quickLookPanelProvider: @MainActor () -> (any QuickLookPanelProtocol)? = { SystemQuickLookPanel.shared() }
    /// The Quick Look panel while it is open (without creating it): when the tree gets focus the
    /// open panel looks for its controller again (MAC-G001).
    public var visibleQuickLookPanel: @MainActor () -> (any QuickLookPanelProtocol)? = {
        guard SystemQuickLookPanel.exists, let panel = SystemQuickLookPanel.shared(), panel.isVisible else { return nil }
        return panel
    }
    /// The pasteboard of Copy Address from the chrome (tests use a private one).
    public var pasteboard: NSPasteboard
    /// Whether menus run their AppKit tracking loop (off in tests: menus are built and recorded).
    public var showsMenus: Bool

    /// Dependencies; the defaults are the system implementations.
    public init(
        environment: AccessibilityEnvironment = .shared,
        icons: any LocationIconProviding,
        screens: any ScreenProviding = SystemScreens(),
        titleBarActions: any TitleBarActionReading = SystemTitleBarActionReader(),
        menuPopper: (any ContextMenuPresenter.MenuPopping)? = nil,
        functionKeys: KeyEquivalentFormatter = KeyEquivalentFormatter(usesStandardFunctionKeys: SystemFunctionKeyPreferenceReader().usesStandardFunctionKeys()),
        searchSuggestions: (any SearchSuggestionProviding)? = nil,
        addressResolutionHandler: AddressResolutionHandler? = nil,
        events: any ChromeEventState = SystemEventState(),
        pasteboard: NSPasteboard = .general,
        showsMenus: Bool = true
    ) {
        self.environment = environment
        self.icons = icons
        self.screens = screens
        self.titleBarActions = titleBarActions
        self.menuPopper = menuPopper ?? SystemMenuPopper()
        self.functionKeys = functionKeys
        self.searchSuggestions = searchSuggestions
        self.addressResolutionHandler = addressResolutionHandler
        self.events = events
        self.pasteboard = pasteboard
        self.showsMenus = showsMenus
    }

    /// The drop-description HUD shared by the chrome's drop targets (OPS-024).
    public private(set) lazy var dropDescription = DropDescriptionPanel(environment: environment)
    /// The drop description of the drag over one of the chrome's targets, for the status bar
    /// (OPS-024: the status bar shows the same text as the HUD).
    public let dropStatus = ChromeDropStatus()
    /// The system scroll bar preference for the custom scrolling surfaces (the tab strip's
    /// overflow, A11Y-G102); the app passes its shared observer, tests a fixed source.
    public lazy var scrollerStyle = ScrollerStyleObserver()
}

/// The text of the drop description while a drag hovers a valid drop target of a window
/// (observed by the status bars, OPS-024); `nil` otherwise. The chrome's targets report here;
/// the app can forward the item views' descriptions too.
@Observable
public final class ChromeDropStatus {
    /// "Move to “Docs”" / „Nach „Docs“ verschieben“ while a drag hovers a target (D-74).
    public private(set) var text: String?
    /// The window whose target the drag hovers.
    public private(set) var windowID: UUID?

    init() {}

    /// Reports the description of the hovered target (`nil`: no valid target any more).
    public func set(_ text: String?, windowID: UUID?) {
        if self.text != text { self.text = text }
        let window = text == nil ? nil : windowID
        if self.windowID != window { self.windowID = window }
    }

    /// The text for a window's status bar.
    public func text(forWindow id: UUID) -> String? {
        windowID == id ? text : nil
    }
}
