import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import QuartzCore
import QuickLookUI

/// The outline view of the Details layout. It renders the rows and forwards every interaction
/// to the shared controllers, so AppKit's own click, drag-select, type-select and arrow-key
/// behaviour never competes with the Windows model:
///
/// - mouse: selection clicks, double-click opening, slow-click rename, rubber band from the
///   empty part of a row (VIEW-183), file drags from the icon or name (OPS-034), secondary click
///   and ⌃-click menus, right-button drags (OPS-025), middle-click new tabs (TAB-028), hover
///   (VIEW-143), info tips and single-click hover selection;
/// - keyboard: ``KeyInputRouting`` for bindings and moves, and a text-input client for
///   type-ahead, so dead keys, Option characters and input methods compose (MENUS-G11);
/// - Services (MAC-G092), Quick Look panel control (MAC-G003), spring-loading destinations
///   (VIEW-145) and the accessibility of the empty state (A11Y-G018).
@MainActor
final class DetailsOutlineView: NSOutlineView, NSTextInputClient, NSSpringLoadingDestination {
    /// The layout.
    weak var controller: DetailsViewController?
    /// The folder row under a drag (spring-loading target).
    var hoveredDropNode: DetailsNode? {
        didSet { if hoveredDropNode !== oldValue, let info = currentDraggingInfo { info.resetSpringLoading() } }
    }
    /// The empty-state text exposed as a static-text child (A11Y-G018).
    var emptyStateLabel: String? {
        didSet { if emptyStateLabel != oldValue { emptyStateElement = nil } }
    }
    private var emptyStateElement: NSAccessibilityElement?
    /// The state's child is a busy indicator (loading, A11Y-G018).
    var emptyStateIsBusy = false {
        didSet { if emptyStateIsBusy != oldValue { emptyStateElement = nil } }
    }
    private let dropHighlightLayer = CAShapeLayer()
    /// Whether the whole view is highlighted as the drop target (VIEW-145).
    private(set) var showsBackgroundDropHighlight = false
    private var markedText = NSMutableAttributedString()
    private var hoverTrackingArea: NSTrackingArea?
    private weak var currentDraggingInfo: (any NSDraggingInfo)?
    private var isLiveScrolling = false

    private var context: BrowserContext? { controller?.context }

    // MARK: Hit testing helpers

    private func point(of event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    override func frameOfOutlineCell(atRow row: Int) -> NSRect {
        // Group rows draw their own chevron (VIEW-051); no system disclosure triangle.
        if let node = item(atRow: row) as? DetailsNode, node.groupID != nil { return .zero }
        return super.frameOfOutlineCell(atRow: row)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let context, let controller else { return super.mouseDown(with: event) }
        ItemPointerTracking.mouseDown(event, in: self, surface: controller, context: context) { [weak self] event, id, isSecondary in
            self?.beginItemDrag(with: event, anchor: id, isSecondary: isSecondary)
        }
    }

    private func beginItemDrag(with event: NSEvent, anchor: ItemID, isSecondary: Bool) {
        guard let context, let controller else { return }
        let items = ItemPointerTracking.draggedItems(anchor: anchor, context: context)
        context.dragSource.beginDrag(of: items, from: self, event: event, isSecondaryButton: isSecondary,
                                     iconFrame: { controller.iconFrame(of: $0) }, image: { controller.iconImage(of: $0.id) })
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let context, let controller else { return super.rightMouseDown(with: event) }
        ItemPointerTracking.rightMouseDown(event, in: self, surface: controller, context: context) { [weak self] event, id, isSecondary in
            self?.beginItemDrag(with: event, anchor: id, isSecondary: isSecondary)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? { nil }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, let context, let controller else { return super.otherMouseUp(with: event) }
        if case .item(let id, _) = controller.hit(at: point(of: event)) {
            context.selection.middleClick(id, modifiers: event.modifierFlags)
        }
    }

    // MARK: Hover (VIEW-143, VIEW-092, VIEW-170)

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect, .cursorUpdate],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        updateHover(at: point(of: event), modifiers: event.modifierFlags)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        clearHover()
    }

    /// Updates hover, single-click hover selection and the info tip for a pointer position.
    func updateHover(at point: NSPoint, modifiers: NSEvent.ModifierFlags) {
        guard let context, let controller, !isLiveScrolling, NSEvent.pressedMouseButtons == 0 else { return }
        let row = self.row(at: point)
        let node = controller.tree.node(at: row)
        let highlights = context.setting(AppSettings.Keys.viewHighlightOnHover) || context.setting(AppSettings.Keys.generalClickItems) == .singleClick
        controller.setHoveredRow(node?.itemID != nil && highlights ? row : nil)
        let hit = controller.hit(at: point)
        let id = hit.itemID
        context.selection.pointerEntered(id, modifiers: modifiers)
        if let id, let frame = controller.frame(of: .item(id)), let window {
            let screen = window.convertToScreen(convert(frame, to: nil))
            context.infoTips.pointerMoved(over: id, frame: screen, nameIsTruncated: controller.isNameTruncated(id))
        } else {
            context.infoTips.pointerMoved(over: nil, frame: nil, nameIsTruncated: false)
        }
        if context.setting(AppSettings.Keys.generalClickItems) == .singleClick, case .item(_, .name) = hit {
            NSCursor.pointingHand.set()
        }
    }

    private func clearHover() {
        controller?.setHoveredRow(nil)
        context?.selection.cancelHoverSelection()
        context?.infoTips.pointerMoved(over: nil, frame: nil, nameIsTruncated: false)
    }

    /// Live scrolling suppresses hover and info tips (VIEW-143).
    func setLiveScrolling(_ scrolling: Bool) {
        isLiveScrolling = scrolling
        if scrolling {
            clearHover()
            context?.infoTips.hide()
        }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let context else { return super.keyDown(with: event) }
        if hasMarkedText() {
            // An input method composes: nothing but the composition gets the key (MENUS-G11).
            inputContext?.handleEvent(event)
            return
        }
        context.selection.cancelPendingRename()
        // With Keyboard navigation on, ⇧Tab from the rows focuses the column headers before the
        // previous area of the window (A11Y-G133, help rows K13 and K15); Tab from the headers
        // returns here, and the rows' Tab and ⇧Tab otherwise cycle the window's areas.
        if KeyChordTranslation.chord(for: event) == KeyChord(.tab, [.shift]), let header = headerView, header.canBecomeKeyView,
           window?.makeFirstResponder(header) == true {
            return
        }
        switch context.keys.handleKeyDown(event) {
        case .handled:
            return
        case .typing:
            interpretKeyEvents([event])
        case .ignored:
            switch KeyChordTranslation.chord(for: event) {
            case KeyChord(.tab)?: window?.selectNextKeyView(self)
            case KeyChord(.tab, [.shift])?: window?.selectPreviousKeyView(self)
            default: nextResponder?.keyDown(with: event)
            }
        }
    }

    override func cancelOperation(_ sender: Any?) {
        context?.keys.cancelOperation()
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        // An open Quick Look panel looks for its controller again (MAC-G001).
        if became { context?.host?.quickLookControlMayHaveMoved() }
        if became { controller?.selectionDidChange() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            context?.typeSelect.reset()
            context?.infoTips.hide()
            controller?.selectionDidChange()
        }
        return resigned
    }

    // MARK: NSTextInputClient (type-ahead, MENUS-G11)

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        markedText = NSMutableAttributedString()
        let isRepeat = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
        context?.typeSelect.handle(text: text, isRepeat: isRepeat)
    }

    override func doCommand(by selector: Selector) {
        // Named keys never reach the text-input path (KeyInputRouting handles them).
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let attributed = string as? NSAttributedString {
            markedText = NSMutableAttributedString(attributedString: attributed)
        } else {
            markedText = NSMutableAttributedString(string: string as? String ?? "")
        }
    }

    func unmarkText() {
        markedText = NSMutableAttributedString()
    }

    func selectedRange() -> NSRange { NSRange(location: NSNotFound, length: 0) }

    func markedRange() -> NSRange { markedText.length > 0 ? NSRange(location: 0, length: markedText.length) : NSRange(location: NSNotFound, length: 0) }

    func hasMarkedText() -> Bool { markedText.length > 0 }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }

    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        let focused = context?.tab.selection.focusedID.flatMap { controller?.frame(of: .item($0)) } ?? NSRect(x: 0, y: 0, width: 1, height: 1)
        return window.convertToScreen(convert(focused, to: nil))
    }

    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    // MARK: Services (MAC-G092)

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if ServicesRequestor.serves(urls: servicesURLs, sendType: sendType, returnType: returnType) { return self }
        // Continuity Camera's photos, scans and sketches go into the folder (CMD-273).
        if ContinuityCameraImport.serves(tab: controller?.context?.tab, sendType: sendType, returnType: returnType) { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    // MARK: Accessibility (A11Y-G004, A11Y-G018, VIEW-192)

    override func accessibilityPerformShowMenu() -> Bool {
        context?.menus.presentForFocusedItem(modifiers: [])
        return true
    }

    /// The state's value while no items are shown, "23 results" for search results (A11Y-G023).
    override func accessibilityValue() -> Any? {
        if let value = super.accessibilityValue() as? String, !value.isEmpty { return value }
        return context?.searchResultsAccessibilityValue ?? super.accessibilityValue()
    }

    override func accessibilityChildren() -> [Any]? {
        var children = super.accessibilityChildren() ?? []
        if let emptyStateLabel {
            let element = emptyStateElement ?? makeEmptyStateElement(emptyStateLabel)
            emptyStateElement = element
            children.append(element)
        }
        return children
    }

    private func makeEmptyStateElement(_ label: String) -> NSAccessibilityElement {
        let role: NSAccessibility.Role = emptyStateIsBusy ? .busyIndicator : .staticText
        let element = NSAccessibilityElement.element(withRole: role, frame: .zero, label: label, parent: self) as? NSAccessibilityElement
            ?? NSAccessibilityElement()
        element.setAccessibilityValue(label)
        element.setAccessibilityFrameInParentSpace(NSRect(x: 0, y: 0, width: bounds.width, height: rowHeight * 2))
        return element
    }

    /// The empty-state accessibility element (tests).
    var emptyStateAccessibilityElement: NSAccessibilityElement? {
        _ = accessibilityChildren()
        return emptyStateElement
    }

    // MARK: Drag destination

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        currentDraggingInfo = sender
        return super.draggingEntered(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        endDragFeedback()
        context?.host?.dropTrayDragLeft(sender)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        // NSTableView does not implement this optional method on every macOS version; calling
        // super unconditionally raises "unrecognized selector".
        if NSOutlineView.instancesRespond(to: #selector(NSOutlineView.draggingEnded(_:))) { super.draggingEnded(sender) }
        endDragFeedback()
        context?.host?.dropTrayDragEnded()
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        super.concludeDragOperation(sender)
        endDragFeedback()
    }

    /// Shows or hides the ring around the visible area that marks the folder itself as the drop
    /// target (a drop on a file or on empty space, VIEW-145).
    func setBackgroundDropHighlight(_ shows: Bool) {
        showsBackgroundDropHighlight = shows
        guard shows else {
            dropHighlightLayer.removeFromSuperlayer()
            return
        }
        wantsLayer = true
        if dropHighlightLayer.superlayer == nil { layer?.addSublayer(dropHighlightLayer) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dropHighlightLayer.zPosition = 999
        dropHighlightLayer.fillColor = nil
        dropHighlightLayer.lineWidth = 3
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dropHighlightLayer.strokeColor = Theme.dropTargetBorder.cgColor
        }
        let rect = visibleRect.insetBy(dx: 2, dy: 2)
        dropHighlightLayer.path = CGPath(roundedRect: rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
        CATransaction.commit()
    }

    private func endDragFeedback() {
        currentDraggingInfo = nil
        hoveredDropNode = nil
        // Rows the drag expanded collapse again when it leaves or ends elsewhere (VIEWS-G236).
        controller?.collapseDragExpandedFolders(outside: nil)
        controller?.setDropTargetRow(nil)
        context?.dropTarget.dragExited()
        context?.host?.springLoading.dragExited()
    }

    // MARK: NSSpringLoadingDestination (VIEW-145, NAV-G014)

    private var springFolder: FileItem? {
        guard let controller, let node = hoveredDropNode, let item = controller.tree.item(of: node), ItemFacts.isDropFolder(item) else { return nil }
        return item
    }

    func springLoadingEntered(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        springLoadingOptions()
    }

    func springLoadingUpdated(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        springLoadingOptions()
    }

    private func springLoadingOptions() -> NSSpringLoadingOptions {
        guard let host = context?.host, let item = springFolder else { return [] }
        host.springLoading.configuration = SpringLoadingController.Configuration(settings: host.context.settings, environment: host.context.environment.accessibility)
        if hoveredDropNode?.disclosure == .collapsed {
            // A collapsed folder row expands in place after the spring-loading delay, also while
            // "Open folders while dragging over them" is off: it does not navigate (VIEWS-G236).
            host.springLoading.dragEntered(.disclosureRow) { [weak self] in self?.springFolderActivated() }
            return host.springLoading.options(for: .disclosureRow, forceClickActivates: false)
        }
        guard case .navigate = host.context.tab.window?.spring.action(for: .item(item)) ?? .none else { return [] }
        host.springLoading.dragEntered(.folder) { [weak self] in self?.springFolderActivated() }
        return host.springLoading.options(for: .folder)
    }

    func springLoadingActivated(_ activated: Bool, draggingInfo: any NSDraggingInfo) {
        guard activated else { return }
        springFolderActivated()
    }

    private func springFolderActivated() {
        if let node = hoveredDropNode, node.disclosure == .collapsed, springFolder != nil {
            controller?.expandForDrag(node)
            // Continuing to rest on the expanded row waits for a new delay before it may open.
            currentDraggingInfo?.resetSpringLoading()
            return
        }
        guard let context, let item = springFolder, let spring = context.tab.window?.spring else { return }
        let action = spring.action(for: .item(item))
        let tab = context.tab
        Task { await spring.activate(action, in: tab) }
    }

    func springLoadingHighlightChanged(_ draggingInfo: any NSDraggingInfo) {}

    func springLoadingExited(_ draggingInfo: any NSDraggingInfo) {
        context?.host?.springLoading.dragExited()
    }

    // MARK: Quick Look panel control (MAC-G003)

    // The panel calls these on the main thread.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { context?.host != nil }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let panel else { return }
            context?.host?.takeQuickLookControl(of: panel)
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let panel else { return }
            context?.host?.quickLook.releaseControl(of: panel)
        }
    }
}
