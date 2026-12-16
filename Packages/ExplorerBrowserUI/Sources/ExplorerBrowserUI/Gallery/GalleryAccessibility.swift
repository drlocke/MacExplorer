import Accessibility
import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The accessibility of the Gallery (A11Y-G005, A11Y-G018, A11Y-G041):
///
/// - The grid is an `AXList` (subrole `AXCollectionList`) labelled "Gallery" with the value
///   "Gallery, <N> items, <M> selected"; its children are one `AXList` per month (subrole
///   `AXSectionList`) whose first child is the month heading, then the month's thumbnails. Sorted
///   by name there are no months and the thumbnails are the grid's children.
/// - Every thumbnail is a virtual element (created lazily, cached per item), so VoiceOver reaches
///   off-screen pictures without scrolling. It reads "Photo, IMG_4211.HEIC, taken 3 March 2026 at
///   10:14, 4032 × 3024"; press opens, Show Menu opens its context menu, the custom actions are the
///   item commands; its row and column ranges let VoiceOver move by row.
/// - Setting the selected children changes the Model's selection; the VoiceOver cursor on an
///   element scrolls it into view.
@MainActor
final class GalleryAccessibility {
    private unowned let controller: GalleryViewController
    private let elements = AccessibilityElementCache<ItemID, GalleryItemElement>()
    private var sectionElements: [String: GallerySectionElement] = [:]
    private var cachedChildren: [Any]?
    private var emptyStateElement: NSAccessibilityElement?
    private weak var lastFocusedElement: GalleryItemElement?
    /// The number of `children()` builds (tests).
    private(set) var childrenBuildCount = 0

    /// The empty-state text (A11Y-G018).
    var emptyStateLabel: String? {
        didSet {
            if emptyStateLabel != oldValue {
                emptyStateElement = nil
                cachedChildren = nil
            }
        }
    }

    /// The container value while no items are shown.
    var emptyStateValue: String?
    /// The state's child is a busy indicator (loading, A11Y-G018).
    var emptyStateIsBusy = false {
        didSet { if emptyStateIsBusy != oldValue { emptyStateElement = nil } }
    }

    init(controller: GalleryViewController) {
        self.controller = controller
    }

    /// The timeline changed.
    func contentsDidChange() {
        cachedChildren = nil
        elements.retainOnly(controller.items.map(\.id))
        let sections = Set(controller.timeline.sections.map(\.id))
        sectionElements = sectionElements.filter { sections.contains($0.key) }
    }

    /// "Gallery".
    var containerLabel: String { controller.context?.tab.titleInfo.baseTitle ?? loc("gallery.accessibility.label") }

    /// "Gallery, 340 items, 3 selected".
    var containerValue: String {
        if let emptyStateValue { return emptyStateValue }
        let tab = controller.context?.tab
        return loc("grid.accessibility.value \(containerLabel) \(controller.items.count) \(tab?.selection.count ?? 0)")
    }

    private var isGrouped: Bool { controller.timeline.sections.contains { !$0.title.isEmpty } }

    /// The grid's children: the month lists (or the thumbnails) and the empty state.
    func children() -> [Any] {
        if let cachedChildren { return cachedChildren }
        childrenBuildCount += 1
        var children: [Any] = []
        let host = controller.documentView
        if isGrouped {
            children = controller.timeline.sections.map { sectionElement($0.id) }
        } else {
            children = controller.items.indices.map { element(at: $0, parent: host) }
        }
        if let emptyStateLabel {
            let element = emptyStateElement ?? makeEmptyStateElement(emptyStateLabel)
            emptyStateElement = element
            children.append(element)
        }
        cachedChildren = children
        return children
    }

    /// The children of a month: its heading, then its thumbnails.
    func children(ofSection sectionID: String) -> [Any] {
        guard let index = controller.timeline.sections.firstIndex(where: { $0.id == sectionID }),
              controller.pageLayout.sections.indices.contains(index) else { return [] }
        let parent = sectionElement(sectionID)
        var result: [Any] = []
        if let header = controller.headerViews[sectionID] {
            header.setAccessibilityParent(parent)
            result.append(header)
        }
        for item in controller.pageLayout.sections[index].items { result.append(element(at: item, parent: parent)) }
        return result
    }

    /// The visible thumbnails (or the visible months).
    func visibleChildren() -> [Any] {
        let visible = controller.pageLayout.items(intersecting: controller.documentView.visibleRect)
        if isGrouped {
            let sections = controller.pageLayout.sections(intersecting: controller.documentView.visibleRect)
            return sections.compactMap { controller.timeline.sections.indices.contains($0) ? sectionElement(controller.timeline.sections[$0].id) : nil }
        }
        return visible.map { element(at: $0, parent: controller.documentView) }
    }

    /// The visible children of one month.
    func visibleChildren(ofSection sectionID: String) -> [Any] {
        let visible = controller.pageLayout.items(intersecting: controller.documentView.visibleRect)
        let parent = sectionElement(sectionID)
        return visible.filter { controller.sectionIndex(ofItemAt: $0).map { controller.timeline.sections[$0].id } == sectionID }
            .map { element(at: $0, parent: parent) }
    }

    /// The selected thumbnails.
    func selectedChildren() -> [Any] {
        guard let tab = controller.context?.tab else { return [] }
        return tab.selection.selectedItems.compactMap { item in controller.index(of: item.id).map { element(at: $0, parent: parent(ofItemAt: $0)) } }
    }

    /// The selected thumbnails of one month.
    func selectedChildren(ofSection sectionID: String) -> [Any] {
        (selectedChildren() as? [GalleryItemElement] ?? []).filter { element in
            controller.index(of: element.itemID).flatMap { controller.sectionIndex(ofItemAt: $0) }.map { controller.timeline.sections[$0].id } == sectionID
        }
    }

    /// Accessibility changed the selection (A11Y-G041).
    func setSelectedChildren(_ children: [Any]) {
        let ids = children.compactMap { ($0 as? GalleryItemElement)?.itemID }
        controller.context?.tab.selection.setSelection(ids, focus: ids.first, cause: .programmatic)
    }

    /// The element of an item.
    func element(for id: ItemID) -> GalleryItemElement? {
        controller.index(of: id).map { element(at: $0, parent: parent(ofItemAt: $0)) }
    }

    /// The label of an item changed (its description arrived, A11Y-G122): VoiceOver re-reads it.
    func labelDidChange(of id: ItemID) {
        guard let element = element(for: id) else { return }
        NSAccessibility.post(element: element, notification: .titleChanged)
    }

    /// The element under a screen point.
    func hitTest(screenPoint: NSPoint) -> Any? {
        let view = controller.documentView
        guard let window = view.window else { return nil }
        let point = view.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        if let index = controller.pageLayout.item(at: point) { return element(at: index, parent: parent(ofItemAt: index)) }
        if let header = controller.pageLayout.header(at: point), controller.timeline.sections.indices.contains(header) {
            return controller.headerViews[controller.timeline.sections[header].id]
        }
        return view
    }

    /// The focused thumbnail.
    func focusedElement() -> Any? {
        controller.context?.tab.selection.focusedID.flatMap { element(for: $0) }
    }

    /// Moves the VoiceOver cursor with the focus (A11Y-G029).
    @discardableResult
    func postFocusChanged(to id: ItemID) -> AnyObject? {
        guard let element = element(for: id) else { return nil }
        if let lastFocusedElement, lastFocusedElement !== element { lastFocusedElement.isFocusedElement = false }
        lastFocusedElement = element
        element.postFocusChanged()
        return element
    }

    // MARK: Elements

    private func parent(ofItemAt index: Int) -> Any {
        guard isGrouped, let section = controller.sectionIndex(ofItemAt: index), controller.timeline.sections.indices.contains(section) else {
            return controller.documentView
        }
        return sectionElement(controller.timeline.sections[section].id)
    }

    private func element(at index: Int, parent: Any) -> GalleryItemElement {
        let id = controller.items[index].id
        let element = elements.element(for: id) { GalleryItemElement(itemID: id, owner: self, host: controller.documentView) }
        element.setAccessibilityParent(parent)
        return element
    }

    private func sectionElement(_ sectionID: String) -> GallerySectionElement {
        if let element = sectionElements[sectionID] { return element }
        let element = GallerySectionElement(sectionID: sectionID, owner: self, host: controller.documentView)
        sectionElements[sectionID] = element
        return element
    }

    private func makeEmptyStateElement(_ label: String) -> NSAccessibilityElement {
        let view = controller.documentView
        let role: NSAccessibility.Role = emptyStateIsBusy ? .busyIndicator : .staticText
        let element = NSAccessibilityElement.element(withRole: role, frame: .zero, label: label, parent: view) as? NSAccessibilityElement
            ?? NSAccessibilityElement()
        element.setAccessibilityValue(label)
        element.setAccessibilityFrameInParentSpace(NSRect(x: 0, y: 0, width: view.bounds.width, height: 48))
        return element
    }

    // MARK: Element queries

    fileprivate func item(of element: GalleryItemElement) -> FileItem? {
        controller.index(of: element.itemID).map { controller.items[$0] }
    }

    fileprivate func frame(of element: GalleryItemElement) -> NSRect {
        controller.frame(of: .item(element.itemID)) ?? .zero
    }

    fileprivate func label(of element: GalleryItemElement) -> String? {
        item(of: element).map { controller.accessibilityLabel(of: $0) }
    }

    fileprivate func descriptor(of element: GalleryItemElement) -> AXItemDescriptor? {
        item(of: element).flatMap { controller.accessibilityDescriptor(for: $0) }
    }

    fileprivate func isSelected(_ element: GalleryItemElement) -> Bool {
        controller.context?.tab.selection.isSelected(element.itemID) ?? false
    }

    fileprivate func setSelected(_ element: GalleryItemElement, _ selected: Bool) {
        guard let selection = controller.context?.tab.selection, selection.isSelected(element.itemID) != selected else { return }
        selection.toggle(element.itemID, cause: .toggle)
    }

    fileprivate func index(of element: GalleryItemElement) -> Int {
        guard let index = controller.index(of: element.itemID) else { return 0 }
        guard isGrouped, let section = controller.sectionIndex(ofItemAt: index) else { return index }
        return index - controller.pageLayout.sections[section].items.lowerBound
    }

    fileprivate func rowAndColumn(of element: GalleryItemElement) -> (row: Int, column: Int)? {
        guard let index = controller.index(of: element.itemID), let position = controller.pageLayout.gridPosition(of: index) else { return nil }
        guard isGrouped, let section = controller.sectionIndex(ofItemAt: index), let firstRow = controller.pageLayout.sections[section].items.first
            .flatMap({ controller.pageLayout.gridPosition(of: $0)?.row }) else { return position }
        return (position.row - firstRow, position.column)
    }

    fileprivate func press(_ element: GalleryItemElement) -> Bool { controller.accessibilityOpen(element.itemID) }

    fileprivate func showMenu(_ element: GalleryItemElement) -> Bool { controller.accessibilityShowMenu(for: element.itemID) }

    fileprivate func scrollToVisible(_ element: GalleryItemElement) { controller.reveal([element.itemID], position: .minimal) }

    fileprivate func customActions(of element: GalleryItemElement) -> (actions: [NSAccessibilityCustomAction], source: AnyObject)? {
        item(of: element).flatMap { controller.accessibilityActions(for: $0) }
    }

    fileprivate func title(ofSection sectionID: String) -> String? {
        controller.timeline.sections.first { $0.id == sectionID }?.title
    }

    fileprivate func frame(ofSection sectionID: String) -> NSRect {
        guard let index = controller.timeline.sections.firstIndex(where: { $0.id == sectionID }),
              controller.pageLayout.sections.indices.contains(index) else { return .zero }
        return controller.pageLayout.sections[index].frame
    }

    fileprivate func rowCount(ofSection sectionID: String) -> Int {
        guard let index = controller.timeline.sections.firstIndex(where: { $0.id == sectionID }),
              controller.pageLayout.sections.indices.contains(index) else { return 0 }
        return controller.pageLayout.sections[index].rows.count
    }

    fileprivate func columnCount(ofSection sectionID: String) -> Int {
        guard let index = controller.timeline.sections.firstIndex(where: { $0.id == sectionID }),
              controller.pageLayout.sections.indices.contains(index) else { return 0 }
        return controller.pageLayout.sections[index].rows.map(\.items.count).max() ?? 0
    }
}

/// The virtual element of one thumbnail.
nonisolated final class GalleryItemElement: VirtualAccessibilityElement, AXCustomContentProvider, @unchecked Sendable {
    /// The item.
    let itemID: ItemID
    private weak var owner: GalleryAccessibility?
    private var actionSource: AnyObject?

    @MainActor
    init(itemID: ItemID, owner: GalleryAccessibility, host: NSView) {
        self.itemID = itemID
        self.owner = owner
        super.init(host: host, role: .cell, frame: { .zero })
        // The identifier of ``AXItemDescriptor`` (the item's stable hash), set once.
        setAccessibilityIdentifier(AccessibilityIdentifier.fileListItem(AccessibilityIdentifier.stableHash(itemID.rawValue)))
        let element = self
        frameInHost = { [weak owner, weak element] in
            guard let owner, let element else { return .zero }
            return owner.frame(of: element)
        }
        onPress = { [weak owner, weak element] in
            guard let owner, let element else { return false }
            return owner.press(element)
        }
        onShowMenu = { [weak owner, weak element] in
            guard let owner, let element else { return false }
            return owner.showMenu(element)
        }
    }

    private func onMain<T>(_ body: @MainActor (GalleryAccessibility, GalleryItemElement) -> T?) -> T? {
        let owner = self.owner
        let element = MainThreadTransfer(value: self)
        nonisolated(unsafe) var result: T?
        MainActor.assumeIsolated {
            guard let owner else { return }
            result = body(owner, element.value)
        }
        return result
    }

    override func accessibilityLabel() -> String? { onMain { $0.label(of: $1) } }

    override func accessibilityHelp() -> String? { onMain { $0.descriptor(of: $1)?.help } }

    override func accessibilityUserInputLabels() -> [String]? { onMain { $0.descriptor(of: $1)?.inputLabels } ?? [] }

    var accessibilityCustomContent: [AXCustomContent]! {
        get {
            onMain { owner, element -> [AXCustomContent]? in
                guard !AXItemDescriptor.usesHelpFallbackForCustomContent else { return [] }
                return owner.descriptor(of: element)?.makeCustomContent()
            } ?? []
        }
        set {}
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        guard let built = onMain({ $0.customActions(of: $1) }) else { return nil }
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

    /// Scrolls the thumbnail into view.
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

/// The list of one month: an `AXList` with the `AXSectionList` subrole, labelled with the month.
nonisolated final class GallerySectionElement: NSAccessibilityElement, @unchecked Sendable {
    /// The month.
    let sectionID: String
    private weak var owner: GalleryAccessibility?
    private weak var host: NSView?

    @MainActor
    init(sectionID: String, owner: GalleryAccessibility, host: NSView) {
        self.sectionID = sectionID
        self.owner = owner
        self.host = host
        super.init()
        setAccessibilityRole(.list)
        setAccessibilitySubrole(GridAccessibilityNames.sectionList)
        setAccessibilityParent(host)
        setAccessibilityElement(true)
    }

    private func onMain<T>(_ body: @MainActor (GalleryAccessibility, GallerySectionElement) -> T?) -> T? {
        let owner = self.owner
        let element = MainThreadTransfer(value: self)
        nonisolated(unsafe) var result: T?
        MainActor.assumeIsolated {
            guard let owner else { return }
            result = body(owner, element.value)
        }
        return result
    }

    override func accessibilityLabel() -> String? { onMain { $0.title(ofSection: $1.sectionID) } }

    override func accessibilityChildren() -> [Any]? { onMain { $0.children(ofSection: $1.sectionID) } }

    override func accessibilityVisibleChildren() -> [Any]? { onMain { $0.visibleChildren(ofSection: $1.sectionID) } }

    override func accessibilitySelectedChildren() -> [Any]? { onMain { $0.selectedChildren(ofSection: $1.sectionID) } }

    override func accessibilityRowCount() -> Int { onMain { $0.rowCount(ofSection: $1.sectionID) } ?? 0 }

    override func accessibilityColumnCount() -> Int { onMain { $0.columnCount(ofSection: $1.sectionID) } ?? 0 }

    override func accessibilityFrame() -> NSRect {
        let host = self.host
        return onMain { owner, element -> NSRect? in
            guard let host else { return nil }
            return NSAccessibility.screenRect(fromView: host, rect: owner.frame(ofSection: element.sectionID))
        } ?? .zero
    }
}
