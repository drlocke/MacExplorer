import Accessibility
import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The identity of an item element: the item, and its group when a multi-valued group key
/// shows it in several groups (VIEW-056).
nonisolated struct GridElementKey: Hashable, Sendable {
    var groupID: String?
    var itemID: ItemID
}

/// The accessibility of the collection layouts (A11Y-G005, A11Y-G006, A11Y-G018, A11Y-G041):
///
/// - The collection view is an `AXList` (subrole `AXCollectionList`) labelled "Items" with the
///   value "<folder>, <N> items, <M> selected"; grouped, its children are one `AXList` per group
///   (subrole `AXSectionList`) whose first child is the group's heading (level 2, expanded state,
///   press toggles, the collapse actions).
/// - Every item is a virtual element (``GridItemElement``) created lazily from an element cache,
///   so VoiceOver reaches off-screen items without scrolling; `accessibilityVisibleChildren`
///   lists the visible ones. The item speaks the same A11Y-G002 label as in Details; press
///   opens, Show Menu opens its context menu, the custom actions are the item commands; its
///   index, row and column ranges give the position ("12 of 340", VO-↑/↓ by row in grids).
/// - Setting the selected children or an element's selected state changes the Model's
///   selection (A11Y-G041); scrolling to an element (VoiceOver cursor, `AXScrollToVisible`)
///   reveals the item.
/// - The children array is cached until the contents change, so later queries are cheap on
///   100 000-item folders.
@MainActor
final class GridAccessibility {
    private unowned let controller: IconGridViewController
    private let items = AccessibilityElementCache<GridElementKey, GridItemElement>()
    private var headers: [String: GridHeaderElement] = [:]
    private var sectionElements: [String: GridSectionElement] = [:]
    private var cachedChildren: [Any]?
    private var emptyStateElement: NSAccessibilityElement?
    private weak var focusedItemElement: GridItemElement?
    /// Increments when item descriptions may have changed (contents, appearance, settings).
    private(set) var revision = 0
    /// The number of `children()` builds (tests: cached calls do not rebuild).
    private(set) var childrenBuildCount = 0

    /// The empty-state text (A11Y-G018), `nil` while items are shown.
    var emptyStateLabel: String? {
        didSet {
            if emptyStateLabel != oldValue {
                emptyStateElement = nil
                cachedChildren = nil
            }
        }
    }

    /// The container value of an empty, loading or failed state (A11Y-G018), `nil` with items.
    var emptyStateValue: String?
    /// The state's child is a busy indicator (loading, A11Y-G018).
    var emptyStateIsBusy = false {
        didSet { if emptyStateIsBusy != oldValue { emptyStateElement = nil } }
    }

    init(controller: IconGridViewController) {
        self.controller = controller
    }

    // MARK: Invalidation

    /// The contents changed: children are rebuilt on the next query and removed items' elements
    /// are dropped.
    func contentsDidChange() {
        cachedChildren = nil
        revision += 1
        if items.count > 0 {
            items.retainOnly(controller.allElementKeys())
        }
        let groups = Set(controller.groupIDs)
        headers = headers.filter { groups.contains($0.key) }
        sectionElements = sectionElements.filter { groups.contains($0.key) }
    }

    /// Descriptions may have changed (cut state, badges, settings) without new contents.
    func appearanceDidChange() {
        revision += 1
    }

    // MARK: Container

    /// Whether the items are grouped (one section list per group).
    var isGrouped: Bool { controller.isGrouped }

    /// "Items".
    var containerLabel: String { loc("grid.accessibility.label") }

    /// "Downloads, 340 items, 3 selected" (the state's value while no items are shown); search
    /// results say "23 results" (A11Y-G023).
    var containerValue: String {
        if let emptyStateValue { return emptyStateValue }
        if let results = controller.context?.searchResultsAccessibilityValue { return results }
        let tab = controller.context?.tab
        let name = tab?.titleInfo.baseTitle ?? ""
        let count = tab?.contents.counts.visible ?? 0
        let selected = tab?.selection.count ?? 0
        return loc("grid.accessibility.value \(name) \(count) \(selected)")
    }

    /// Every child of the container: the items (or the section lists) and the empty state.
    func children() -> [Any] {
        if let cachedChildren { return cachedChildren }
        childrenBuildCount += 1
        var children: [Any] = []
        let view = controller.collectionView
        if controller.isGrouped {
            for section in controller.sectionIndices {
                guard let groupID = controller.groupID(ofSection: section) else { continue }
                children.append(sectionElement(groupID: groupID, section: section))
            }
        } else if let section = controller.sectionIndices.first {
            let count = controller.displayedCount(ofSection: section)
            children.reserveCapacity(count + 1)
            if items.count < count { items.reserveCapacity(count) }
            let role = controller.presentation.style.itemRole
            controller.forEachShownItemID(inSection: section) { index, id in
                children.append(itemElement(key: GridElementKey(groupID: nil, itemID: id), position: GridPosition(section: section, item: index),
                                            parent: view, host: view, role: role))
            }
        }
        if let emptyStateLabel {
            let element = emptyStateElement ?? makeEmptyStateElement(emptyStateLabel)
            emptyStateElement = element
            children.append(element)
        }
        cachedChildren = children
        return children
    }

    /// The children of a group's section list: its heading and its items.
    func children(ofSection groupID: String) -> [Any] {
        guard let section = controller.section(ofGroup: groupID) else { return [] }
        let element = sectionElement(groupID: groupID, section: section)
        var children: [Any] = [headerElement(groupID: groupID, parent: element)]
        children.reserveCapacity(controller.displayedCount(ofSection: section) + 1)
        let host = controller.collectionView
        let role = controller.presentation.style.itemRole
        controller.forEachShownItemID(inSection: section) { index, id in
            children.append(itemElement(key: GridElementKey(groupID: groupID, itemID: id), position: GridPosition(section: section, item: index),
                                        parent: element, host: host, role: role))
        }
        return children
    }

    /// The visible children (A11Y-G005: only on-screen items).
    func visibleChildren() -> [Any] {
        let positions = controller.visiblePositions
        if controller.isGrouped {
            let sections = Set(positions.map(\.section)).union(controller.visibleHeaderSections)
            return sections.sorted().compactMap { section in controller.groupID(ofSection: section).map { sectionElement(groupID: $0, section: section) } }
        }
        return positions.compactMap { itemElement(at: $0, parent: controller.collectionView) }
    }

    /// The visible items of one section list.
    func visibleChildren(ofSection groupID: String) -> [Any] {
        guard let section = controller.section(ofGroup: groupID) else { return [] }
        let element = sectionElement(groupID: groupID, section: section)
        var result: [Any] = []
        if controller.visibleHeaderSections.contains(section) { result.append(headerElement(groupID: groupID, parent: element)) }
        result += controller.visiblePositions.filter { $0.section == section }.compactMap { itemElement(at: $0, parent: element) }
        return result
    }

    /// The elements of the selected items.
    func selectedChildren() -> [Any] {
        guard let tab = controller.context?.tab else { return [] }
        return tab.selection.selectedItems.compactMap { item in
            controller.position(of: item.id).flatMap { itemElement(at: $0, parent: parentElement(ofSection: $0.section)) }
        }
    }

    /// Accessibility changed the selection (A11Y-G041): the Model follows.
    func setSelectedChildren(_ children: [Any]) {
        let ids = children.compactMap { ($0 as? GridItemElement)?.itemID }
        controller.context?.tab.selection.setSelection(ids, focus: ids.first, cause: .programmatic)
    }

    /// The rows of the container (the only section) or a section list.
    func rowCount(section: Int?) -> Int {
        guard let section = section ?? (controller.isGrouped ? nil : controller.sectionIndices.first) else { return 0 }
        return controller.accessibilityRowCount(ofSection: section)
    }

    /// The columns of the container (the only section) or a section list.
    func columnCount(section: Int?) -> Int {
        guard let section = section ?? (controller.isGrouped ? nil : controller.sectionIndices.first) else { return 0 }
        return controller.accessibilityColumnCount(ofSection: section)
    }

    /// The element under a screen point.
    func hitTest(screenPoint: NSPoint) -> Any? {
        let view = controller.collectionView
        guard let window = view.window else { return nil }
        let point = view.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        switch controller.hit(at: point) {
        case .item(let id, _):
            guard let position = controller.position(of: id) else { return view }
            return itemElement(at: position, parent: parentElement(ofSection: position.section))
        case .groupHeader(let groupID, _):
            guard let section = controller.section(ofGroup: groupID) else { return view }
            return headerElement(groupID: groupID, parent: sectionElement(groupID: groupID, section: section))
        case .background:
            return view
        }
    }

    /// The element with the keyboard focus (A11Y-G029).
    func focusedElement() -> Any? {
        if let groupID = controller.focusedGroupID, let section = controller.section(ofGroup: groupID) {
            return headerElement(groupID: groupID, parent: sectionElement(groupID: groupID, section: section))
        }
        guard let id = controller.context?.tab.selection.focusedID, let position = controller.position(of: id) else { return nil }
        return itemElement(at: position, parent: parentElement(ofSection: position.section))
    }

    /// The element of an item (the rotor's Selected and Cut Items, A11Y-G009).
    func element(forItem id: ItemID) -> GridItemElement? {
        guard let position = controller.position(of: id) else { return nil }
        return itemElement(at: position, parent: parentElement(ofSection: position.section))
    }

    /// The heading element of a group (the rotor's Headings).
    func headingElement(forGroup groupID: String) -> GridHeaderElement? {
        guard let section = controller.section(ofGroup: groupID) else { return nil }
        return headerElement(groupID: groupID, parent: sectionElement(groupID: groupID, section: section))
    }

    /// Moves the VoiceOver cursor with the focused item (VIEW-144, A11Y-G029).
    @discardableResult
    func postFocusChanged(to id: ItemID) -> GridItemElement? {
        guard let position = controller.position(of: id), let element = itemElement(at: position, parent: parentElement(ofSection: position.section)) else { return nil }
        if let focusedItemElement, focusedItemElement !== element { focusedItemElement.isFocusedElement = false }
        focusedItemElement = element
        element.postFocusChanged()
        return element
    }

    /// Posts a focus change to a group header (A11Y-G006).
    func postHeaderFocusChanged(_ groupID: String) {
        guard let section = controller.section(ofGroup: groupID) else { return }
        let element = headerElement(groupID: groupID, parent: sectionElement(groupID: groupID, section: section))
        element.postFocusChanged()
    }

    /// Reports a collapsed or expanded group (A11Y-G006: `.layoutChanged` with the header).
    func postGroupToggled(_ groupID: String) {
        cachedChildren = nil
        guard let section = controller.section(ofGroup: groupID) else { return }
        let header = headerElement(groupID: groupID, parent: sectionElement(groupID: groupID, section: section))
        NSAccessibility.post(element: controller.collectionView, notification: .layoutChanged, userInfo: [.uiElements: [header]])
    }

    // MARK: Elements

    private func parentElement(ofSection section: Int) -> Any {
        if controller.isGrouped, let groupID = controller.groupID(ofSection: section) { return sectionElement(groupID: groupID, section: section) }
        return controller.collectionView
    }

    /// The element of an item position (created on first use).
    func itemElement(at position: GridPosition, parent: Any) -> GridItemElement? {
        guard let id = controller.itemID(at: position) else { return nil }
        let key = GridElementKey(groupID: controller.isGrouped ? controller.groupID(ofSection: position.section) : nil, itemID: id)
        return itemElement(key: key, position: position, parent: parent, host: controller.collectionView, role: controller.presentation.style.itemRole)
    }

    /// The element of an item at a known position (the children lists pass the values they
    /// read once for all items).
    private func itemElement(key: GridElementKey, position: GridPosition, parent: Any, host view: NSView, role: NSAccessibility.Role) -> GridItemElement {
        let element = items.element(for: key) {
            GridItemElement(key: key, owner: self, host: view, role: role)
        }
        element.position = position
        if element.assignedParent !== (parent as AnyObject) {
            element.setAccessibilityParent(parent)
            element.assignedParent = parent as AnyObject
        }
        if element.assignedRole != role {
            element.setAccessibilityRole(role)
            element.assignedRole = role
        }
        return element
    }

    private func sectionElement(groupID: String, section: Int) -> GridSectionElement {
        let element = sectionElements[groupID] ?? GridSectionElement(groupID: groupID, owner: self, host: controller.collectionView)
        sectionElements[groupID] = element
        element.section = section
        return element
    }

    private func headerElement(groupID: String, parent: GridSectionElement) -> GridHeaderElement {
        let element = headers[groupID] ?? GridHeaderElement(groupID: groupID, owner: self, host: controller.collectionView)
        headers[groupID] = element
        element.setAccessibilityParent(parent)
        return element
    }

    private func makeEmptyStateElement(_ label: String) -> NSAccessibilityElement {
        let view = controller.collectionView
        let role: NSAccessibility.Role = emptyStateIsBusy ? .busyIndicator : .staticText
        let element = NSAccessibilityElement.element(withRole: role, frame: .zero, label: label, parent: view) as? NSAccessibilityElement
            ?? NSAccessibilityElement()
        element.setAccessibilityValue(label)
        element.setAccessibilityFrameInParentSpace(NSRect(x: 0, y: 0, width: view.bounds.width, height: 48))
        return element
    }

    /// The empty-state element (tests).
    var emptyStateAccessibilityElement: NSAccessibilityElement? {
        _ = children()
        return emptyStateElement
    }

    // MARK: Element queries (called by the elements on the main thread)

    fileprivate func descriptor(for element: GridItemElement) -> AXItemDescriptor? {
        if element.descriptorRevision == revision, let cached = element.cachedDescriptor { return cached }
        let descriptor = controller.accessibilityDescriptor(for: element.itemID)
        element.cachedDescriptor = descriptor
        element.descriptorRevision = revision
        return descriptor
    }

    fileprivate func frame(of element: GridItemElement) -> NSRect {
        guard let position = element.position else { return .zero }
        return controller.frame(atPosition: position) ?? .zero
    }

    /// The centre of the item's icon (A11Y-G061); the cell's centre while it is not realized.
    fileprivate func activationPoint(of element: GridItemElement) -> NSPoint {
        if let icon = controller.iconFrame(of: element.itemID) { return NSPoint(x: icon.midX, y: icon.midY) }
        let frame = frame(of: element)
        return NSPoint(x: frame.midX, y: frame.midY)
    }

    fileprivate func isSelected(_ element: GridItemElement) -> Bool {
        controller.context?.tab.selection.isSelected(element.itemID) ?? false
    }

    fileprivate func setSelected(_ element: GridItemElement, _ selected: Bool) {
        guard let selection = controller.context?.tab.selection else { return }
        guard selection.isSelected(element.itemID) != selected else { return }
        selection.toggle(element.itemID, cause: .toggle)
    }

    fileprivate func index(of element: GridItemElement) -> Int {
        element.position?.item ?? 0
    }

    fileprivate func rowAndColumn(of element: GridItemElement) -> (row: Int, column: Int)? {
        element.position.flatMap { controller.accessibilityRowAndColumn(of: $0) }
    }

    fileprivate func press(_ element: GridItemElement) -> Bool {
        controller.accessibilityOpen(element.itemID)
    }

    fileprivate func showMenu(_ element: GridItemElement) -> Bool {
        controller.accessibilityShowMenu(for: element.itemID)
    }

    fileprivate func scrollToVisible(_ element: GridItemElement) {
        controller.reveal([element.itemID], position: .minimal)
    }

    fileprivate func focus(_ element: GridItemElement) {
        guard let selection = controller.context?.tab.selection, selection.focusedID != element.itemID else { return }
        controller.reveal([element.itemID], position: .minimal)
    }

    fileprivate func customActions(for element: GridItemElement) -> (actions: [NSAccessibilityCustomAction], source: AnyObject)? {
        controller.accessibilityActions(for: element.itemID)
    }

    fileprivate func label(ofGroup groupID: String) -> String? {
        controller.group(withID: groupID)?.label
    }

    fileprivate func value(ofGroup groupID: String) -> String? {
        guard let group = controller.group(withID: groupID) else { return nil }
        let collapsed = controller.context?.tab.contents.collapsedGroups.contains(groupID) ?? false
        return collapsed ? loc("group.accessibility.collapsed \(group.count)") : loc("group.accessibility.expanded \(group.count)")
    }

    fileprivate func isExpanded(_ groupID: String) -> Bool {
        !(controller.context?.tab.contents.collapsedGroups.contains(groupID) ?? false)
    }

    fileprivate func toggle(_ groupID: String) -> Bool {
        controller.context?.selection.toggleGroup(groupID, allGroups: false)
        return true
    }

    fileprivate func groupActions(_ groupID: String) -> [NSAccessibilityCustomAction] {
        controller.groupAccessibilityActions(groupID)
    }

    fileprivate func headerFrame(_ groupID: String) -> NSRect {
        controller.section(ofGroup: groupID).flatMap { controller.headerFrame(ofSection: $0) } ?? .zero
    }

    fileprivate func sectionFrame(_ groupID: String) -> NSRect {
        controller.section(ofGroup: groupID).flatMap { controller.sectionFrame(ofSection: $0) } ?? .zero
    }

    fileprivate func rows(ofGroup groupID: String) -> Int {
        controller.section(ofGroup: groupID).map { controller.accessibilityRowCount(ofSection: $0) } ?? 0
    }

    fileprivate func columns(ofGroup groupID: String) -> Int {
        controller.section(ofGroup: groupID).map { controller.accessibilityColumnCount(ofSection: $0) } ?? 0
    }

    fileprivate func selectedChildren(ofGroup groupID: String) -> [Any] {
        guard let section = controller.section(ofGroup: groupID), let tab = controller.context?.tab else { return [] }
        let element = sectionElement(groupID: groupID, section: section)
        return (0..<controller.displayedCount(ofSection: section)).compactMap { index -> GridItemElement? in
            guard let id = controller.itemID(at: GridPosition(section: section, item: index)), tab.selection.isSelected(id) else { return nil }
            return itemElement(at: GridPosition(section: section, item: index), parent: element)
        }
    }
}

// MARK: - Elements

/// The virtual element of one item (A11Y-G005): the A11Y-G002 label, help, Voice Control names
/// and custom content of ``AXItemDescriptor`` (computed when asked and cached per revision), the
/// selected state, the position and the item's actions.
nonisolated final class GridItemElement: VirtualAccessibilityElement, AXCustomContentProvider, @unchecked Sendable {
    /// The identity.
    let key: GridElementKey
    /// The item.
    var itemID: ItemID { key.itemID }
    /// The position in the layout (updated whenever the element is handed out).
    var position: GridPosition?
    private weak var owner: GridAccessibility?
    fileprivate var cachedDescriptor: AXItemDescriptor?
    fileprivate var descriptorRevision = -1
    private var actionSource: AnyObject?

    /// The role last given to the element (a layout switch changes it).
    fileprivate var assignedRole: NSAccessibility.Role
    /// The parent last given to the element (the container or a section list).
    fileprivate weak var assignedParent: AnyObject?

    /// An element of an item. The first accessibility children of a folder create one per
    /// item (100 000 in the largest folders, GATE-R1), so the element answers its frame,
    /// activation point, press and menu through its owner instead of per-element closures.
    @MainActor
    init(key: GridElementKey, owner: GridAccessibility, host: NSView, role: NSAccessibility.Role) {
        self.key = key
        self.owner = owner
        assignedRole = role
        assignedParent = host
        super.init(host: host, role: role, frame: { .zero })
    }

    /// The identifier of ``AXItemDescriptor`` (the item's stable hash), computed when asked
    /// instead of stored at creation: storing it gave every element AppKit's attribute storage,
    /// a large part of the first `accessibilityChildren()` of a 100 000-item folder (GATE-R1).
    override func accessibilityIdentifier() -> String? {
        explicitIdentifier ?? AccessibilityIdentifier.fileListItem(AccessibilityIdentifier.stableHash(key.itemID.rawValue))
    }

    override func setAccessibilityIdentifier(_ accessibilityIdentifier: String?) {
        explicitIdentifier = accessibilityIdentifier
    }

    /// An identifier set from outside (the descriptor sets the same one).
    private var explicitIdentifier: String?

    /// The frame in screen coordinates, from the item's cell (also for items that have no view).
    override func accessibilityFrame() -> NSRect {
        onMain { owner, element -> NSRect? in
            guard let host = element.hostView else { return nil }
            return NSAccessibility.screenRect(fromView: host, rect: owner.frame(of: element))
        } ?? .zero
    }

    /// Voice Control clicks the icon, not the middle of the cell (A11Y-G061).
    override func accessibilityActivationPoint() -> NSPoint {
        onMain { owner, element -> NSPoint? in
            guard let host = element.hostView, let window = host.window else { return nil }
            return window.convertPoint(toScreen: host.convert(owner.activationPoint(of: element), to: nil))
        } ?? .zero
    }

    override func accessibilityPerformPress() -> Bool { onMain { $0.press($1) } ?? false }

    override func accessibilityPerformShowMenu() -> Bool { onMain { $0.showMenu($1) } ?? false }

    private func onMain<T>(_ body: @MainActor (GridAccessibility, GridItemElement) -> T?) -> T? {
        let owner = self.owner
        let element = MainThreadTransfer(value: self)
        nonisolated(unsafe) var result: T?
        MainActor.assumeIsolated {
            guard let owner else { return }
            result = body(owner, element.value)
        }
        return result
    }

    override func accessibilityLabel() -> String? { onMain { $0.descriptor(for: $1)?.label } }

    /// The language of the label (A11Y-G019), from the item's descriptor.
    override var accessibilityLanguageCode: String? {
        get { onMain { $0.descriptor(for: $1)?.language } }
        set {}
    }

    override func accessibilityHelp() -> String? { onMain { $0.descriptor(for: $1)?.help } }

    override func accessibilityUserInputLabels() -> [String]? { onMain { $0.descriptor(for: $1)?.inputLabels } ?? [] }

    var accessibilityCustomContent: [AXCustomContent]! {
        get {
            onMain { owner, element -> [AXCustomContent]? in
                guard !AXItemDescriptor.usesHelpFallbackForCustomContent else { return [] }
                return owner.descriptor(for: element)?.makeCustomContent()
            } ?? []
        }
        set {}
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let built = onMain({ $0.customActions(for: $1) }) else { return nil }
        actionSource = built.source
        return built.actions
    }

    override func isAccessibilitySelected() -> Bool { onMain { $0.isSelected($1) } ?? false }

    override func setAccessibilitySelected(_ accessibilitySelected: Bool) {
        _ = onMain { owner, element -> Bool? in
            owner.setSelected(element, accessibilitySelected)
            return true
        }
    }

    override func accessibilityIndex() -> Int { onMain { $0.index(of: $1) } ?? 0 }

    override func accessibilityRowIndexRange() -> NSRange {
        guard let position = onMain({ $0.rowAndColumn(of: $1) }) else { return NSRange(location: 0, length: 0) }
        return NSRange(location: position.row, length: 1)
    }

    override func accessibilityColumnIndexRange() -> NSRange {
        guard let position = onMain({ $0.rowAndColumn(of: $1) }) else { return NSRange(location: 0, length: 0) }
        return NSRange(location: position.column, length: 1)
    }

    override func setAccessibilityFocused(_ accessibilityFocused: Bool) {
        guard accessibilityFocused else { return }
        _ = onMain { owner, element -> Bool? in
            owner.focus(element)
            return true
        }
    }

    /// Scrolls the item into view (VoiceOver cursor moves, A11Y-G005).
    func scrollToVisible() {
        _ = onMain { owner, element -> Bool? in
            owner.scrollToVisible(element)
            return true
        }
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityActionNames() -> [NSAccessibility.Action] {
        var names = super.accessibilityActionNames()
        let scroll = NSAccessibility.Action(rawValue: GridAccessibilityNames.scrollToVisible)
        if !names.contains(scroll) { names.append(scroll) }
        return names
    }

    @available(macOS, deprecated: 10.10)
    override func accessibilityPerformAction(_ action: NSAccessibility.Action) {
        if action.rawValue == GridAccessibilityNames.scrollToVisible {
            scrollToVisible()
            return
        }
        super.accessibilityPerformAction(action)
    }
}

/// Hands an accessibility element to a main-actor closure of the same thread: AppKit queries
/// accessibility on the main thread only, so the element never crosses threads.
nonisolated struct MainThreadTransfer<Value>: @unchecked Sendable {
    let value: Value
}

/// The names of attributes and actions without a Swift symbol.
nonisolated enum GridAccessibilityNames {
    /// `NSAccessibilityScrollToVisibleAction`.
    static let scrollToVisible = "AXScrollToVisible"
    /// `NSAccessibilityCollectionListSubrole`.
    static let collectionList = NSAccessibility.Subrole(rawValue: "AXCollectionList")
    /// `NSAccessibilitySectionListSubrole`.
    static let sectionList = NSAccessibility.Subrole(rawValue: "AXSectionList")
}

/// The heading of a group (A11Y-G006): level 2, the group's label, the count and expanded
/// state as value, press toggles, the collapse actions.
nonisolated final class GridHeaderElement: VirtualAccessibilityElement, @unchecked Sendable {
    /// The group.
    let groupID: String
    private weak var owner: GridAccessibility?

    @MainActor
    init(groupID: String, owner: GridAccessibility, host: NSView) {
        self.groupID = groupID
        self.owner = owner
        super.init(host: host, role: GroupHeaderView.headingRole, frame: { .zero })
        frameInHost = { [weak owner] in owner?.headerFrame(groupID) ?? .zero }
        onPress = { [weak owner] in owner?.toggle(groupID) ?? false }
    }

    private func onMain<T>(_ body: @MainActor (GridAccessibility, GridHeaderElement) -> T?) -> T? {
        let owner = self.owner
        let element = MainThreadTransfer(value: self)
        nonisolated(unsafe) var result: T?
        MainActor.assumeIsolated {
            guard let owner else { return }
            result = body(owner, element.value)
        }
        return result
    }

    override func accessibilityLabel() -> String? { onMain { $0.label(ofGroup: $1.groupID) } }

    override func accessibilityValue() -> Any? { onMain { $0.value(ofGroup: $1.groupID) } }

    override func isAccessibilityExpanded() -> Bool { onMain { $0.isExpanded($1.groupID) } ?? true }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? { onMain { $0.groupActions($1.groupID) } }

    @available(macOS, deprecated: 10.10)
    override func accessibilityAttributeValue(_ attribute: NSAccessibility.Attribute) -> Any? {
        if attribute.rawValue == GroupHeaderView.headingLevelAttribute { return GroupHeaderView.headingLevel }
        return super.accessibilityAttributeValue(attribute)
    }

    /// The heading level (tests).
    var accessibilityHeadingLevel: Int { GroupHeaderView.headingLevel }
}

/// The section list of a group (A11Y-G005): an `AXList` with the `AXSectionList` subrole whose
/// first child is the heading.
nonisolated final class GridSectionElement: NSAccessibilityElement, @unchecked Sendable {
    /// The group.
    let groupID: String
    /// The section index (updated when handed out).
    var section = 0
    private weak var owner: GridAccessibility?
    private weak var host: NSView?

    @MainActor
    init(groupID: String, owner: GridAccessibility, host: NSView) {
        self.groupID = groupID
        self.owner = owner
        self.host = host
        super.init()
        setAccessibilityRole(.list)
        setAccessibilitySubrole(GridAccessibilityNames.sectionList)
        setAccessibilityParent(host)
        setAccessibilityElement(true)
    }

    private func onMain<T>(_ body: @MainActor (GridAccessibility, GridSectionElement) -> T?) -> T? {
        let owner = self.owner
        let element = MainThreadTransfer(value: self)
        nonisolated(unsafe) var result: T?
        MainActor.assumeIsolated {
            guard let owner else { return }
            result = body(owner, element.value)
        }
        return result
    }

    override func accessibilityLabel() -> String? { onMain { $0.label(ofGroup: $1.groupID) } }

    override func accessibilityChildren() -> [Any]? { onMain { $0.children(ofSection: $1.groupID) } }

    override func accessibilityVisibleChildren() -> [Any]? { onMain { $0.visibleChildren(ofSection: $1.groupID) } }

    override func accessibilitySelectedChildren() -> [Any]? { onMain { $0.selectedChildren(ofGroup: $1.groupID) } }

    override func accessibilityRowCount() -> Int { onMain { $0.rows(ofGroup: $1.groupID) } ?? 0 }

    override func accessibilityColumnCount() -> Int { onMain { $0.columns(ofGroup: $1.groupID) } ?? 0 }

    override func accessibilityFrame() -> NSRect {
        let host = self.host
        return onMain { owner, element -> NSRect? in
            guard let host else { return nil }
            return NSAccessibility.screenRect(fromView: host, rect: owner.sectionFrame(element.groupID))
        } ?? .zero
    }
}

/// The VoiceOver rotor APIs take `NSAccessibilityElementProtocol` elements (A11Y-G009). The
/// virtual elements implement the Objective-C `NSAccessibilityElement` protocol's members
/// (frame and parent) through `NSAccessibilityElement`, but Swift cannot declare the
/// conformance (the overlay's `accessibilityIdentifier()` optionality differs), so the element
/// classes adopt the protocol at run time and are handed out through ``element(_:)``.
nonisolated enum AccessibilityElementConformance {
    /// Adopts the protocol for the virtual element classes (idempotent).
    static let adopted: Void = {
        guard let rotorProtocol = objc_getProtocol("NSAccessibilityElement") else { return }
        for type in [GridItemElement.self, GridHeaderElement.self, GalleryItemElement.self] as [AnyClass] {
            class_addProtocol(type, rotorProtocol)
        }
    }()

    /// An element as the rotor's element type.
    static func element(_ object: AnyObject?) -> (any NSAccessibilityElementProtocol)? {
        _ = adopted
        return object as? any NSAccessibilityElementProtocol
    }
}
