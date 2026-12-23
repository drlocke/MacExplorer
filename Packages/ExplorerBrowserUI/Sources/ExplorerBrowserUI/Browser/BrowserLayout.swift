import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The layout families the content area switches between (VIEW-001). Each family has one
/// controller; the icon layouts share one controller with different sizes.
public enum BrowserLayoutFamily: String, Hashable, Sendable, CaseIterable {
    /// Details (`NSOutlineView`, VIEW-007).
    case details
    /// Extra large, large, medium and small icons (VIEW-002 … VIEW-005).
    case icons
    /// List (column-major, VIEW-006).
    case list
    /// Tiles (VIEW-008).
    case tiles
    /// Content (VIEW-009).
    case content
    /// The Home page (PANE-040): fixed sections, no view layouts.
    case home
    /// The Gallery (PANE-057): the photo timeline, no view layouts.
    case gallery
    /// A comparison (CMP-001): two folders or two files, no items of its own.
    case comparison
    /// The overview of a group of servers or of all servers (SRV-004).
    case servers

    /// The family of a layout.
    public init(_ layout: ViewLayout) {
        switch layout {
        case .details: self = .details
        case .extraLargeIcons, .largeIcons, .mediumIcons, .smallIcons: self = .icons
        case .list: self = .list
        case .tiles: self = .tiles
        case .content: self = .content
        }
    }
}

/// One layout of the content area (the extension point of VIEW-001): Details
/// (``DetailsViewController``) and the collection-view layouts (``IconGridViewController`` for
/// the icon sizes, List, Tiles and Content). The ``BrowserViewController`` owns the active layout, forwards
/// the ``BrowserViewControlling`` requests and the model changes to it, and places overlays
/// (empty states, placeholders) over its ``contentInsetsForOverlays``.
///
/// A layout renders the tab's ``ContentsSnapshot`` (the same snapshot in every layout, so
/// switching swaps only the view, VIEW-001) and reports geometry through its ``surface``, so the
/// shared controllers of ``BrowserContext`` work unchanged.
@MainActor
protocol BrowserLayout: AnyObject {
    /// The family.
    var family: BrowserLayoutFamily { get }
    /// The controller of the layout's view (added as a child of the browser view controller).
    var viewController: NSViewController { get }
    /// The geometry and navigation of the items.
    var surface: any ItemSurface { get }
    /// The view that takes keyboard focus.
    var initialFirstResponder: NSView { get }
    /// The layout's key views in Tab order (with Keyboard navigation on, Tab and ⇧Tab also stop
    /// at controls such as the Details column headers, A11Y-G133); the item view by default.
    var keyViews: [NSView] { get }
    /// The scroll view of the items.
    var scrollView: NSScrollView { get }
    /// The area overlays must not cover (the Details header), in the layout view's coordinates.
    var contentInsetsForOverlays: NSEdgeInsets { get }

    /// Starts showing the context's tab (all data is read from the model).
    func attach(to context: BrowserContext)
    /// Stops observing (the layout is replaced or the view is released).
    func detach()

    /// The displayed contents changed.
    func contentsDidChange(_ change: ContentsChange)
    /// The resolved view settings or relevant app settings changed (columns, sizes, options).
    func viewSettingsDidChange()
    /// The drawing state of items changed (cut, tags, badges).
    func invalidateAppearance(of ids: Set<ItemID>)
    /// Loads the icons of the realized items that `matches` selects again (a folder picture
    /// was chosen or removed in Properties, PANE-139); layouts without folder previews ignore it.
    func reloadIcons(where matches: (FileItem) -> Bool)

    /// The items visible now, top to bottom.
    var visibleItemIDs: [ItemID] { get }
    /// The first visible item and its offset.
    var scrollAnchor: NavigationHistory.ScrollAnchor? { get }
    /// Scrolls to a stored anchor.
    func restoreScroll(_ anchor: NavigationHistory.ScrollAnchor)
    /// Scrolls items into view.
    func reveal(_ ids: [ItemID], position: ScrollPosition)

    /// The rename host of an item (after scrolling it into view), `nil` when it is not shown.
    func renameHost(for id: ItemID) -> (any RenameEditorHost)?
    /// Details: Size All Columns to Fit (other layouts ignore it).
    func sizeColumnsToFit()
    /// The icon image of an item as displayed (drag images, Quick Look zooms).
    func iconImage(of id: ItemID) -> NSImage?
    /// Whether an item's name is truncated (VIEW-173).
    func isNameTruncated(_ id: ItemID) -> Bool
    /// Shows the empty-state accessibility child of the item container (A11Y-G018).
    func setEmptyStateAccessibility(label: String?, value: String?)
    /// The same with the role of the state's child: a busy indicator while the folder loads or a
    /// search gathers (A11Y-G018), static text otherwise.
    func setEmptyStateAccessibility(label: String?, value: String?, isBusy: Bool)

    /// The items one screen before and after the visible ones (metadata prefetch, VIEWS-G272).
    var prefetchItemIDs: [ItemID] { get }
    /// Live scrolling started or ended: hover and info tips pause while it runs (VIEW-143).
    func setLiveScrolling(_ scrolling: Bool)
    /// The inline rename editor closed: a reload that waited for it continues.
    func renameDidEnd()
    /// The icon size is about to change by a zoom (VIEW-011): the layout keeps the anchor (the
    /// item under the pointer, or the focused item) at its place on screen.
    func prepareForZoom(anchor: ZoomAnchor)
    /// A page with its own size (the Gallery rows, PANE-061) zooms itself; `false` = the view
    /// settings' icon size applies.
    func zoomPage(_ direction: ZoomDirection, anchor: ZoomAnchor) -> Bool
    /// Whether a page zoom is possible (`nil` = the view settings decide).
    func canZoomPage(_ direction: ZoomDirection) -> Bool?
    /// The size a page shows for the status-bar slider (`nil` = the view settings' icon size).
    var pageSize: Double? { get }
    /// Sets the page's size from the slider; `false` = the view settings' icon size applies.
    func setPageSize(_ size: Double) -> Bool
    /// The headings of the page for the VoiceOver rotor (Home sections, month and group
    /// headers), in reading order.
    var accessibilityHeadings: [BrowserAccessibilityHeading] { get }
    /// The accessibility element of an item, scrolled into view and realised (the rotor's
    /// Selected and Cut Items); `nil` when the item is not shown.
    func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)?
}

/// What stays in place while the icon size changes (VIEW-011).
enum ZoomAnchor: Equatable {
    /// The item under a point of the item view (⌘-scroll, pinch).
    case point(NSPoint)
    /// The focused item, else the first selected or first visible one (⌘+ / ⌘−, the slider).
    case focusedItem
}

extension BrowserLayout {
    func setEmptyStateAccessibility(label: String?, value: String?, isBusy: Bool) {
        setEmptyStateAccessibility(label: label, value: value)
    }
}

extension BrowserLayout {
    var keyViews: [NSView] { [initialFirstResponder] }
    var prefetchItemIDs: [ItemID] { [] }
    func reloadIcons(where matches: (FileItem) -> Bool) {}
    func setLiveScrolling(_ scrolling: Bool) {}
    func renameDidEnd() {}
    func prepareForZoom(anchor: ZoomAnchor) {}
    func zoomPage(_ direction: ZoomDirection, anchor: ZoomAnchor) -> Bool { false }
    func canZoomPage(_ direction: ZoomDirection) -> Bool? { nil }
    var pageSize: Double? { nil }
    func setPageSize(_ size: Double) -> Bool { false }
    var accessibilityHeadings: [BrowserAccessibilityHeading] { [] }
    func accessibilityElement(for id: ItemID) -> (any NSAccessibilityElementProtocol)? { nil }
}

/// A heading of the content area for the VoiceOver rotor (A11Y-G009): Home section titles,
/// Gallery months and group headers. The App hands them to the window's rotor provider
/// (`WindowRotorProvider.setHeadings(for: .content)`, one `RotorEntry` per heading).
public struct BrowserAccessibilityHeading {
    /// A stable identity (the section or group identifier; the rotor's loading token).
    public var id: String
    /// The spoken label ("Quick access").
    public var label: String
    /// Scrolls the heading into view and returns its element; `nil` when it is gone.
    public var resolve: @MainActor () -> (any NSAccessibilityElementProtocol)?

    /// A heading.
    public init(id: String, label: String, resolve: @escaping @MainActor () -> (any NSAccessibilityElementProtocol)?) {
        self.id = id
        self.label = label
        self.resolve = resolve
    }
}
