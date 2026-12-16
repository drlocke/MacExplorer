import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The part of an item view under the pointer.
enum ItemHitPart: Hashable, Sendable {
    /// The icon (drag source, rename is not started here).
    case icon
    /// The name text (drag source, slow-click rename).
    case name
    /// The item check box (VIEW-191).
    case checkBox
    /// The disclosure chevron of a folder row in Details (VIEWS-G230): toggles the row without
    /// changing the selection (⌥: recursively).
    case disclosure
    /// The rest of the item's row or tile (Details: the empty part of a row starts a rubber
    /// band, VIEW-183; a click selects the row).
    case background
}

/// The part of a group header under the pointer.
enum GroupHitPart: Hashable, Sendable {
    /// The collapse chevron.
    case chevron
    /// The label ("Today (3)"): selects the group's items (VIEW-051).
    case label
    /// The line and empty space of the header.
    case background
}

/// What a point of an item view hits.
enum ItemHit: Hashable, Sendable {
    /// An item.
    case item(ItemID, ItemHitPart)
    /// A group header.
    case groupHeader(String, GroupHitPart)
    /// Empty space.
    case background

    /// The item, when an item was hit.
    var itemID: ItemID? {
        if case .item(let id, _) = self { return id }
        return nil
    }
}

/// A keyboard stop of an item view in display order: an item or a focusable group header
/// (VIEW-051).
enum ItemStop: Hashable, Sendable {
    /// An item.
    case item(ItemID)
    /// A group header.
    case groupHeader(String)

    /// The item of an item stop.
    var itemID: ItemID? {
        if case .item(let id) = self { return id }
        return nil
    }
}

/// A keyboard move in an item view (VIEW-184).
nonisolated enum ItemMove: Hashable, Sendable {
    case up, down, left, right, pageUp, pageDown, home, end
}

/// The layout-specific geometry and navigation of an item view. Every layout (Details, the icon
/// layouts, List, Tiles and Content) implements it, and the shared
/// controllers — selection clicks, keyboard moves, rubber band, drag source, drop target, info
/// tips, context menus, Quick Look zooms — work on any layout through it.
@MainActor
protocol ItemSurface: AnyObject {
    /// The view that shows the items and receives the events (the outline or collection view).
    var itemView: NSView { get }
    /// What `point` (in ``itemView`` coordinates) hits.
    func hit(at point: NSPoint) -> ItemHit
    /// The frame of an item's row or tile in ``itemView`` coordinates, `nil` when not shown.
    func frame(of stop: ItemStop) -> NSRect?
    /// The icon frame of an item in ``itemView`` coordinates (Quick Look zoom, drag images).
    func iconFrame(of id: ItemID) -> NSRect?
    /// The items a rubber-band rectangle intersects (VIEW-183).
    func items(intersecting rect: NSRect) -> [ItemID]
    /// The stop a keyboard move reaches from `current` (layout-aware neighbours, VIEW-184).
    func stop(from current: ItemStop?, move: ItemMove) -> ItemStop?
    /// Scrolls a stop into view.
    func scroll(toVisible stop: ItemStop, position: ScrollPosition)
    /// The focused group header (keyboard focus on a header instead of an item).
    var focusedGroupID: String? { get set }
    /// Whether the last interaction was the keyboard (the focus ring is shown, VIEW-144).
    var showsKeyboardFocus: Bool { get set }
    /// The selection or focus changed: redraw selection, focus ring and check boxes.
    func selectionDidChange()
    /// Whether ⌥← / ⌥→ move the focus ring (grids, List) instead of expanding and collapsing
    /// folders (Details, VIEWS-G231).
    var optionArrowsMoveFocusHorizontally: Bool { get }
    /// The items in display order when the surface arranges them differently from the
    /// snapshot (the Home sections, the provider order of This Mac, the Gallery timeline):
    /// ⇧-click and ⇧-arrow ranges follow it. `nil` = the snapshot's order.
    var displayOrder: [ItemID]? { get }
    /// The sections the surface manages itself instead of the snapshot's groups (the Home
    /// sections, PANE-040): header clicks, header keys, header menus and Collapse All go to it.
    var ownSections: (any SurfaceSections)? { get }
    /// Whether ← / → (and ⌥← / ⌥→) expand and collapse folder rows (Details with disclosure
    /// triangles, VIEWS-G231).
    var handlesDisclosureKeys: Bool { get }
    /// An item shown by the surface at any level (the children of expanded folders in Details).
    func shownItem(withID id: ItemID) -> FileItem?
    /// Whether ⌘-click on an item opens it in a new tab instead of toggling its selection (the
    /// folder tiles and tag chips of Home, TAB-028, A11Y-G113).
    func commandClickOpensInNewTab(_ id: ItemID) -> Bool
    /// Whether the empty part of an item's row (an ``ItemHitPart/background`` hit) counts as
    /// empty space for a secondary click: Details (CMD-273 after the VIEW-183 rule) clears the
    /// selection there and opens the background menu.
    var secondaryClickOnRowBackgroundIsEmptySpace: Bool { get }
}

extension ItemSurface {
    var optionArrowsMoveFocusHorizontally: Bool { false }
    var displayOrder: [ItemID]? { nil }
    var ownSections: (any SurfaceSections)? { nil }
    var handlesDisclosureKeys: Bool { false }
    func shownItem(withID id: ItemID) -> FileItem? { nil }
    func commandClickOpensInNewTab(_ id: ItemID) -> Bool { false }
    var secondaryClickOnRowBackgroundIsEmptySpace: Bool { false }
}

/// Sections of a special page that are not groups of the snapshot (Home: Quick access,
/// Favorites, Recent …). Their identities are the ``ItemStop/groupHeader(_:)`` values of the
/// surface; the shared controllers (clicks, keys, menus) call these instead of the tab's
/// collapsed groups.
@MainActor
protocol SurfaceSections: AnyObject {
    /// Whether a section is collapsed.
    func isCollapsed(_ sectionID: String) -> Bool
    /// Collapses or expands a section.
    func setCollapsed(_ collapsed: Bool, section sectionID: String)
    /// Collapses or expands every section (⌃⌘← / ⌃⌘→, ⌥-click on a chevron).
    func setAllCollapsed(_ collapsed: Bool)
    /// ↩, Space or a click on the header label.
    func activate(_ sectionID: String)
    /// The context-menu target of the header (Appendix A §5.17).
    func menuKind(of sectionID: String) -> ContextMenuLayout.TargetKind
}
