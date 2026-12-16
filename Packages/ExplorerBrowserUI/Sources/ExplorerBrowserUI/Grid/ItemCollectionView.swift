import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import QuartzCore
import QuickLookUI

/// The collection view of the icon layouts, Small icons, List, Tiles and Content. Like the
/// Details outline view it renders the items and forwards every interaction to the shared
/// controllers, so AppKit's own selection, drag and type-select never compete with the Windows
/// model:
///
/// - mouse: selection clicks, double-click opening, slow-click rename, rubber band from empty
///   space with autoscroll (VIEW-183), file drags from the icon or name (OPS-034), secondary and
///   ⌃-click menus, right-button drags (OPS-025), middle-click new tabs (TAB-028), hover
///   (VIEW-143), info tips and single-click hover selection;
/// - ⌘-scroll wheel and pinch zoom (VIEW-011); in List the vertical wheel scrolls horizontally
///   (VIEW-006);
/// - keyboard: ``KeyInputRouting`` for bindings and moves, and a text-input client for
///   type-ahead, so dead keys, Option characters and input methods compose (MENUS-G11);
/// - drops with the Windows/Mac semantics of ``DropTargetController``, the drop highlight,
///   autoscroll near the edges and spring-loaded folders (OPS-026, OPS-037, VIEW-145);
/// - Services (MAC-G092), Quick Look panel control (MAC-G003), truncated-name tooltips
///   (VIEW-173) and the virtual accessibility of the items (A11Y-G005, ``GridAccessibility``).
@MainActor
final class ItemCollectionView: NSCollectionView, NSTextInputClient, NSSpringLoadingDestination, NSViewToolTipOwner {
    /// The layout controller.
    weak var controller: IconGridViewController?
    /// The folder item under a drag (spring-loading target).
    var hoveredDropItem: ItemID? {
        didSet { if hoveredDropItem != oldValue, let info = currentDraggingInfo { info.resetSpringLoading() } }
    }
    /// Whether the whole view is highlighted as the drop target (VIEW-145).
    private(set) var showsBackgroundDropHighlight = false
    private let dropHighlightLayer = CAShapeLayer()
    private var markedText = NSMutableAttributedString()
    private var hoverTrackingArea: NSTrackingArea?
    private weak var currentDraggingInfo: (any NSDraggingInfo)?
    private(set) var isLiveScrolling = false
    /// The drags that autoscrolled the view (tests).
    private(set) var dragAutoscrollCount = 0

    private var context: BrowserContext? { controller?.context }

    override var acceptsFirstResponder: Bool { true }

    nonisolated override var isFlipped: Bool { true }

    private func point(of event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard let context, let controller else { return super.mouseDown(with: event) }
        ItemPointerTracking.mouseDown(event, in: self, surface: controller, context: context) { [weak self] event, id, isSecondary in
            self?.beginItemDrag(with: event, anchor: id, isSecondary: isSecondary)
        }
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

    private func beginItemDrag(with event: NSEvent, anchor: ItemID, isSecondary: Bool) {
        guard let context, let controller else { return }
        let items = ItemPointerTracking.draggedItems(anchor: anchor, context: context)
        context.dragSource.beginDrag(of: items, from: self, event: event, isSecondaryButton: isSecondary,
                                     iconFrame: { controller.iconFrame(of: $0) }, image: { controller.iconImage(of: $0.id) })
    }

    // MARK: Scrolling and zoom (VIEW-006, VIEW-011)

    override func scrollWheel(with event: NSEvent) {
        guard let controller else { return super.scrollWheel(with: event) }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) {
            controller.zoomGestures.scrollWheel(event, at: point(of: event))
            return
        }
        if controller.scrollsHorizontally, abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX), let scrollView = enclosingScrollView {
            // List scrolls only horizontally: vertical wheel and trackpad deltas move it sideways.
            let step = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * max(16, controller.presentation.metrics.itemSize.height)
            let clip = scrollView.contentView
            let maxX = max(0, frame.width - clip.bounds.width)
            let x = min(max(0, clip.bounds.minX - step), maxX)
            if x != clip.bounds.minX {
                clip.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
                scrollView.reflectScrolledClipView(clip)
            }
            return
        }
        super.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        guard let controller else { return super.magnify(with: event) }
        controller.zoomGestures.magnify(event, at: point(of: event))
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
        let hit = controller.hit(at: point)
        let id = hit.itemID
        let highlights = context.setting(AppSettings.Keys.viewHighlightOnHover) || context.setting(AppSettings.Keys.generalClickItems) == .singleClick
        controller.setHoveredItem(highlights ? id : nil)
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
        controller?.setHoveredItem(nil)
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

    // MARK: Truncated-name tooltips (VIEW-173)

    /// Registers a tooltip over every visible item whose name is shortened, while info tips are
    /// off (with info tips the tip's first line is the full name).
    func updateNameToolTips(_ frames: [NSRect]) {
        removeAllToolTips()
        for frame in frames { addToolTip(frame, owner: self, userData: nil) }
    }

    nonisolated func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        MainActor.assumeIsolated {
            controller?.fullNameToolTip(at: point) ?? ""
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
        if became { controller?.firstResponderDidChange() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            context?.typeSelect.reset()
            context?.infoTips.hide()
            controller?.firstResponderDidChange()
        }
        return resigned
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        controller?.windowDidChange()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        // Label plates on custom backgrounds depend on the appearance (VIEWS-G246).
        controller?.appearanceDidChange()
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

    // MARK: Accessibility (A11Y-G005, A11Y-G018, VIEW-192)

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .list }

    override func accessibilitySubrole() -> NSAccessibility.Subrole? {
        (controller?.accessibility.isGrouped ?? false) ? nil : GridAccessibilityNames.collectionList
    }

    override func accessibilityLabel() -> String? { controller?.accessibility.containerLabel }

    override func accessibilityValue() -> Any? { controller?.accessibility.containerValue }

    override func accessibilityChildren() -> [Any]? { controller?.accessibility.children() ?? [] }

    override func accessibilityVisibleChildren() -> [Any]? { controller?.accessibility.visibleChildren() ?? [] }

    override func accessibilitySelectedChildren() -> [Any]? { controller?.accessibility.selectedChildren() ?? [] }

    override func setAccessibilitySelectedChildren(_ accessibilitySelectedChildren: [Any]?) {
        controller?.accessibility.setSelectedChildren(accessibilitySelectedChildren ?? [])
    }

    override func accessibilityRowCount() -> Int { controller?.accessibility.rowCount(section: nil) ?? 0 }

    override func accessibilityColumnCount() -> Int { controller?.accessibility.columnCount(section: nil) ?? 0 }

    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        nonisolated(unsafe) var result: Any?
        MainActor.assumeIsolated {
            result = controller?.accessibility.hitTest(screenPoint: point) ?? self
        }
        return result
    }

    nonisolated override var accessibilityFocusedUIElement: Any? {
        nonisolated(unsafe) var result: Any?
        MainActor.assumeIsolated {
            result = controller?.accessibility.focusedElement() ?? self
        }
        return result
    }

    override func accessibilityPerformShowMenu() -> Bool {
        context?.menus.presentForFocusedItem(modifiers: [])
        return true
    }

    // MARK: Drag destination (OPS-026, OPS-037, VIEW-145)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        currentDraggingInfo = sender
        return updateDrag(sender)
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        currentDraggingInfo = sender
        autoscrollForDrag(sender)
        return updateDrag(sender)
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        endDragFeedback()
        context?.host?.dropTrayDragLeft(sender)
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        endDragFeedback()
        context?.host?.dropTrayDragEnded()
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let context, let controller else { return false }
        let point = convert(sender.draggingLocation, from: nil)
        let proposal = context.dropTarget.proposal(for: sender, over: controller.dropItem(at: point))
        controller.setDropTarget(nil)
        return context.dropTarget.perform(proposal, info: sender, at: point, in: self)
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        endDragFeedback()
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }

    /// Computes the drop proposal for the pointer, highlights its target and returns the operation.
    @discardableResult
    func updateDrag(_ info: any NSDraggingInfo) -> NSDragOperation {
        guard let context, let controller else { return [] }
        let point = convert(info.draggingLocation, from: nil)
        let item = controller.dropItem(at: point)
        let proposal = context.dropTarget.proposal(for: info, over: item)
        context.dropTarget.update(proposal)
        context.host?.dropTrayDragMoved(info)
        switch proposal.highlight {
        case .item(let id):
            controller.setDropTarget(.item(id))
            hoveredDropItem = id
        case .background:
            controller.setDropTarget(.background)
            hoveredDropItem = nil
        case .none:
            controller.setDropTarget(nil)
            hoveredDropItem = nil
        }
        return proposal.operation
    }

    /// Scrolls when a drag hovers near an edge (OPS-037).
    private func autoscrollForDrag(_ info: any NSDraggingInfo) {
        guard let controller, let scrollView = enclosingScrollView else { return }
        let clip = scrollView.contentView
        let point = convert(info.draggingLocation, from: nil)
        let delta = DragAutoscroll.delta(for: point, in: clip.documentVisibleRect, horizontal: controller.scrollsHorizontally)
        guard delta != .zero else { return }
        let maxX = max(0, frame.width - clip.bounds.width)
        let maxY = max(0, frame.height - clip.bounds.height)
        let target = NSPoint(x: min(max(0, clip.bounds.minX + delta.dx), maxX), y: min(max(0, clip.bounds.minY + delta.dy), maxY))
        guard target != clip.bounds.origin else { return }
        clip.scroll(to: target)
        scrollView.reflectScrolledClipView(clip)
        dragAutoscrollCount += 1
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
        hoveredDropItem = nil
        controller?.setDropTarget(nil)
        context?.dropTarget.dragExited()
        context?.host?.springLoading.dragExited()
    }

    // MARK: NSSpringLoadingDestination (VIEW-145, NAV-G014)

    private var springFolder: FileItem? {
        guard let context, let id = hoveredDropItem, let item = context.tab.contents.item(withID: id), ItemFacts.isDropFolder(item) else { return nil }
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
        guard case .navigate = host.context.tab.window?.spring.action(for: .item(item)) ?? .none else { return [] }
        host.springLoading.dragEntered(.folder) { [weak self] in self?.springFolderActivated() }
        return host.springLoading.options(for: .folder)
    }

    func springLoadingActivated(_ activated: Bool, draggingInfo: any NSDraggingInfo) {
        guard activated else { return }
        springFolderActivated()
    }

    private func springFolderActivated() {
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
