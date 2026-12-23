import CoreGraphics
import ExplorerCore
import ExplorerPreview
import Foundation

// MARK: - Browser view (per tab)

/// How an item is scrolled into view.
public nonisolated enum ScrollPosition: String, Hashable, Sendable {
    /// Only as far as needed to make it visible.
    case minimal
    /// Centred (after Up, NAV-081).
    case centered
    /// At the top.
    case top
}

/// A zoom step of the item views (⌘+ / ⌘−, ⌘0, VIEW-030).
public nonisolated enum ZoomDirection: String, Hashable, Sendable {
    /// Larger icons.
    case zoomIn
    /// Smaller icons.
    case zoomOut
    /// The preset size of the checked icon layout (D-65).
    case actualSize
}

/// The content area of one tab (ExplorerBrowserUI's `BrowserViewController`). The tab model and
/// the command handlers drive the views only through this protocol.
///
/// Set on ``TabModel/browserView`` by the UI while the tab's views exist (weakly held); `nil`
/// while the tab is released (VIEWS-G283). `RecordingBrowserViewController` (ExplorerModelTestSupport) is the test double.
public protocol BrowserViewControlling: AnyObject {
    /// Shows the inline rename editor for `item` with the ``RenameCoordinator`` session's
    /// selection (stem selected, OPS-085).
    func beginRename(of item: ItemID)
    /// Ends the inline editor (the coordinator already committed or cancelled).
    func endRename()
    /// Selects (when `selects`) and scrolls items into view (OPS-011, VIEW-193).
    func reveal(_ items: [ItemID], selects: Bool, position: ScrollPosition)
    /// Moves keyboard focus into the item list (⎋ from the search field, SRCH-004).
    func focusItemList()
    /// Details: "Size All Columns to Fit" (VIEW-023).
    func sizeColumnsToFit()
    /// The items currently visible (top to bottom); used by Quick Look scopes and the
    /// metadata scheduler.
    var visibleItemIDs: [ItemID] { get }
    /// The scroll position as the first visible item's identity and offset (NAV-081).
    var scrollAnchor: NavigationHistory.ScrollAnchor? { get }
    /// Restores a stored view state (selection, focus, scroll anchor, expanded folders) once
    /// the items are loaded (NAV-081).
    func restore(_ state: NavigationHistory.ViewState)
    /// Zooms the icon size (VIEW-030, D-65).
    func zoom(_ direction: ZoomDirection)
    /// Opens the context menu of the focused item (⇧⌘M, ⇧F10, D-20).
    func showContextMenuForFocusedItem()
    /// The drawing state of these items changed (cut ghosting, VIEW-141; tags; badges).
    func invalidateAppearance(of items: Set<ItemID>)

    // Column, group and zoom commands (View menu, command bar, status bar; the command handlers
    // and the chrome reach the view only through these members). Every member has a default
    // implementation, so views without columns, groups or icon sizes need not implement them.

    /// Size Column to Fit (VIEW-026): `key`, else the sort column (Details only).
    func sizeColumnToFit(_ key: PropertyKey?)
    /// Checks or unchecks a column (View ▸ Columns ▸, VIEW-021).
    func toggleColumn(_ key: PropertyKey)
    /// Move Column Left/Right (VIEW-024, A11Y-G043); returns whether the column moved.
    func moveColumn(_ key: PropertyKey, by offset: Int) -> Bool
    /// Reset Columns to Default (VIEW-020).
    func resetColumnsToDefault()
    /// Opens the filter drop-down of a column (VIEW-060, the keyboard alternative).
    func showFilter(for key: PropertyKey)
    /// Collapse All Groups / Expand All Groups (⌃⌘← / ⌃⌘→, VIEW-052).
    func setAllGroupsCollapsed(_ collapsed: Bool)
    /// Collapse Group / Expand Group of the focused header, else of the focused item's group.
    func toggleFocusedGroup()
    /// Whether a zoom step is possible (View ▸ Zoom In is disabled at 256 pt, Zoom Out in
    /// Content, Actual Size outside the icon layouts; VIEW-011, D-65).
    func canZoom(_ direction: ZoomDirection) -> Bool
    /// The status-bar size slider (VIEW-011): sets the icon size (16–256 pt) and checks the icon
    /// layout of its band, keeping the focused item in place.
    func setIconSize(_ size: Double)
    /// The icon size the slider shows.
    var iconSize: Double { get }
    /// View ▸ Expand Folder / Expand All Subfolders on folder rows of Details (VIEWS-G231); the
    /// view records the expansion in ``TabModel/expandedFolders``.
    func expand(_ items: [ItemID], recursively: Bool)
    /// View ▸ Collapse Folder / Collapse All Folders (VIEWS-G231).
    func collapse(_ items: [ItemID], recursively: Bool)
    /// The text typed into the open inline rename editor, `nil` while none is open. Closing the
    /// tab or its window during a rename commits it, like any focus loss (TAB-004, OPS-085).
    var pendingRenameText: String? { get }
}

public extension BrowserViewControlling {
    func sizeColumnToFit(_ key: PropertyKey?) {}
    func toggleColumn(_ key: PropertyKey) {}
    func moveColumn(_ key: PropertyKey, by offset: Int) -> Bool { false }
    func resetColumnsToDefault() {}
    func showFilter(for key: PropertyKey) {}
    func setAllGroupsCollapsed(_ collapsed: Bool) {}
    func toggleFocusedGroup() {}
    func canZoom(_ direction: ZoomDirection) -> Bool { false }
    func setIconSize(_ size: Double) {}
    var iconSize: Double { 48 }
    func expand(_ items: [ItemID], recursively: Bool) {}
    func collapse(_ items: [ItemID], recursively: Bool) {}
    var pendingRenameText: String? { nil }
}

// MARK: - Window chrome (per window)

/// A focusable area of the window, in F6 order (D-20).
public nonisolated enum ChromeArea: String, Hashable, Sendable, CaseIterable {
    case tabStrip, navigationBar, commandBar, navigationPane, content, rightPane, statusBar
}

/// Which history menu to show.
public nonisolated enum HistoryDirection: String, Hashable, Sendable {
    case back, forward
}

/// The chrome of one browser window (ExplorerChromeUI's `ExplorerWindowController`).
/// `RecordingChromeController` (ExplorerModelTestSupport) is the test double.
public protocol ChromeControlling: AnyObject {
    /// Focuses the address bar; `editing` enters edit mode with `text` (or the current path)
    /// selected (⌘L, ⌥D, D-35).
    func focusAddressBar(editing: Bool, text: String?)
    /// Focuses the search field, optionally with a prepared query (⌘F, ⌘E).
    func focusSearchField(query: String?)
    /// Shows the recent-locations menu of Back or Forward (NAV-074).
    func showHistoryMenu(_ direction: HistoryDirection)
    /// F6 / ⇧F6: moves focus to the next or previous visible area (D-20).
    func moveFocus(forward: Bool)
    /// Focuses one area.
    func focus(_ area: ChromeArea)
    /// The focused area, `nil` while a sheet or a text field outside the areas is focused.
    var focusedArea: ChromeArea? { get }
    /// Scrolls the tab strip so the tab is visible (after opening or selecting it).
    func revealTab(_ tabID: UUID)
    /// Opens the tab strip's context menu for a tab (keyboard access).
    func showTabContextMenu(for tabID: UUID)
    /// Starts renaming nothing but shows the tab overflow menu (tab strip overflow button).
    func showTabOverflowMenu()
    /// F4 (`address.showHistory`, NAV-060): opens the address bar's history drop-down.
    func showAddressHistory()
    /// ⇧⌘M, ⇧F10, the Menu key (`window.showContextMenu`, CMD-336, MENUS-G20): opens the context
    /// menu of the focused chrome element (the selected navigation-pane node, the command bar,
    /// the status bar, the active tab). Returns `false` when the focus is in the content (the
    /// browser view shows its own menu) or outside the areas.
    func showContextMenuForFocusedElement() -> Bool
    /// Expand to Current Folder (`nav.expandToCurrentFolder`, PANE-021): reveals a location in
    /// the navigation pane (expanding its ancestors), optionally expands its row, selects it and
    /// focuses the tree. Returns whether a row was found (only while the pane is shown).
    func revealInNavigationPane(_ location: Location, expandsTarget: Bool, focuses: Bool) async -> Bool
    /// F2 while the navigation pane has focus (PANE-025): starts renaming the selected node in
    /// place. Returns whether a rename started.
    func renameSelectedNavigationNode() -> Bool
    /// Starts renaming a workspace in its row of the navigation pane (TAB-086). Returns whether
    /// a rename started (not while the pane or the section is hidden).
    func beginRenamingWorkspace(_ id: UUID) -> Bool
    /// Starts renaming a server or a group in its row of the navigation pane (SRV-002). Returns
    /// whether a rename started.
    func beginRenamingServerEntry(_ target: ServerTarget) -> Bool
    /// Find Command or Folder… (`go.findCommandOrFolder`, PAL-001): shows the search panel over the
    /// window with `text` in its field, or closes it when it is shown already.
    func toggleCommandFinder(text: String)
}

public extension ChromeControlling {
    func showAddressHistory() {
        focusAddressBar(editing: true, text: nil)
    }

    func showContextMenuForFocusedElement() -> Bool { false }

    func revealInNavigationPane(_ location: Location, expandsTarget: Bool, focuses: Bool) async -> Bool { false }

    func renameSelectedNavigationNode() -> Bool { false }

    func beginRenamingWorkspace(_ id: UUID) -> Bool { false }

    func beginRenamingServerEntry(_ target: ServerTarget) -> Bool { false }

    func toggleCommandFinder(text: String) {}
}

// MARK: - Preview

/// The Quick Look panel and the preview pane of a window (ExplorerBrowserUI/ChromeUI adopt it
/// with ExplorerPreview's `QuickLookPanelController` and `PreviewPaneViewController`).
/// `RecordingPreviewController` (ExplorerModelTestSupport) is the test double.
public protocol PreviewControlling: AnyObject {
    /// Space: opens or closes the panel for a snapshot (MAC-G008).
    func toggleQuickLook(_ snapshot: QuickLookSnapshot)
    /// Opens the panel (⌥Space full screen).
    func openQuickLook(_ snapshot: QuickLookSnapshot, fullScreen: Bool)
    /// Closes the panel.
    func closeQuickLook()
    /// Whether the panel is visible for this window.
    var isQuickLookVisible: Bool { get }
    /// The selection changed while the panel is open.
    func quickLookSelectionDidChange(_ snapshot: QuickLookSnapshot)
    /// Reloads the preview pane (settings changed, Preview Anyway).
    func refreshPreviewPane()
}

// MARK: - Notifications

/// A local notification (OPS-050).
public nonisolated struct UserNotificationRequest: Hashable, Sendable, Identifiable {
    /// The action of the notification's Show button.
    public enum Action: Hashable, Sendable {
        /// Opens a folder (the destination).
        case showFolder(URL)
        /// Opens the File Operations window with the job's summary (OPS-G034).
        case showSummary(jobID: UUID)
        /// No action.
        case none
    }

    /// A further button that opens a URL (System Settings, a provider's app): "Manage
    /// Storage…" of an upload that failed for lack of storage (OPS-G025).
    public struct LinkAction: Hashable, Sendable {
        /// The identifier the presenter reports back ("manageStorage").
        public var id: String
        /// The button title.
        public var title: String
        /// What the button opens.
        public var url: URL

        /// A button.
        public init(id: String, title: String, url: URL) {
            self.id = id
            self.title = title
            self.url = url
        }
    }

    /// A button that runs model code: the presenter reports the click with
    /// ``AppModel/notificationButtonChosen(_:requestID:)`` ("Delete Oldest Items" of the Trash
    /// size limit, DEV-101).
    public struct Button: Hashable, Sendable {
        /// The identifier reported back.
        public var id: String
        /// The button title.
        public var title: String
        /// Shown as destructive.
        public var isDestructive: Bool

        /// A button.
        public init(id: String, title: String, isDestructive: Bool = false) {
            self.id = id
            self.title = title
            self.isDestructive = isDestructive
        }
    }

    /// The identifier (the job's).
    public var id: UUID
    /// The title (app name is added by the system).
    public var title: String
    /// The body text.
    public var body: String
    /// What Show does.
    public var action: Action
    /// Further buttons after Show (the notification's category actions).
    public var linkActions: [LinkAction]
    /// Buttons answered by the model (after the link buttons).
    public var buttons: [Button]

    /// A request.
    public init(id: UUID = UUID(), title: String, body: String, action: Action = .none, linkActions: [LinkAction] = [], buttons: [Button] = []) {
        self.id = id
        self.title = title
        self.body = body
        self.action = action
        self.linkActions = linkActions
        self.buttons = buttons
    }
}

/// Posts local notifications through `UNUserNotificationCenter` (implemented by the app).
/// Authorization is requested the first time a notification is posted (OPS-050).
/// `RecordingNotificationPresenter` (ExplorerModelTestSupport) is the test double.
public protocol NotificationPresenting: AnyObject {
    /// Posts a notification (asks for authorization first if it was never asked).
    func post(_ notification: UserNotificationRequest) async
    /// Whether notifications are authorized (`nil` = never asked).
    var isAuthorized: Bool? { get }
}

// MARK: - Sharing

/// The view a share menu is anchored to.
public nonisolated struct SharingAnchor: Hashable, Sendable {
    /// The window.
    public var windowID: UUID?
    /// The surface the command came from (command bar button, context menu, menu bar).
    public var surface: CommandSurface
    /// The rectangle in window coordinates to anchor the picker to (`nil` = the surface's
    /// default: the Share button, the clicked row or the focused item).
    public var rect: CGRect?

    /// An anchor.
    public init(windowID: UUID?, surface: CommandSurface, rect: CGRect? = nil) {
        self.windowID = windowID
        self.surface = surface
        self.rect = rect
    }
}

/// Share menus and pickers anchored to views (`NSSharingServicePicker`, implemented by the UI).
/// `RecordingSharingPresenter` (ExplorerModelTestSupport) is the test double.
public protocol SharingPresenting: AnyObject {
    /// Shows the share picker for items (`share.share`).
    func share(_ items: [URL], anchor: SharingAnchor)
    /// Shares through a named service (AirDrop, Mail, Messages; `share.shareMenu` entries).
    func share(_ items: [URL], serviceName: String, anchor: SharingAnchor)
}
