import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import QuickLookUI

/// The document view of the Home page: it takes every click, key and drag of the page and
/// hands them to the shared controllers through the ``HomeViewController`` surface (the Windows
/// click model, type-ahead through the text-input client, context menus, drags out, drops on
/// tiles and chips, pin reordering), like the item views of the other layouts.
@MainActor
final class HomeDocumentView: NSView, NSTextInputClient {
    /// The page.
    weak var controller: HomeViewController?
    private var markedText = NSMutableAttributedString()
    private var hoverTrackingArea: NSTrackingArea?
    private let dropHighlightLayer = CAShapeLayer()
    private let insertionLayer = CALayer()
    private(set) var isLiveScrolling = false

    private var context: BrowserContext? { controller?.context }

    override var acceptsFirstResponder: Bool { true }

    nonisolated override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        focusRingType = .exterior
    }

    // MARK: Focus ring (A11Y-G048)

    /// AppKit draws the system focus ring of the first responder around this mask: the focused
    /// section header, tile, chip or row, shaped like it.
    override var focusRingMaskBounds: NSRect {
        guard window?.firstResponder === self else { return .zero }
        return controller?.focusRingShape?.bounds ?? .zero
    }

    override func drawFocusRingMask() {
        controller?.focusRingShape?.fill()
    }

    private func point(of event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // The list headers and the rename editors take their own clicks; everything else is the page's.
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is HomeListHeaderView || current is NSTextView || current is FileNameTextField || current is NSButton { return hit }
            view = current.superview
        }
        return self
    }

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
        if case .item(let id, _) = controller.hit(at: point(of: event)) { context.selection.middleClick(id, modifiers: event.modifierFlags) }
    }

    private func beginItemDrag(with event: NSEvent, anchor: ItemID, isSecondary: Bool) {
        guard let context, let controller else { return }
        // Virtual entries (tag chips, pinned locations) have no file to drag.
        let items = ItemPointerTracking.draggedItems(anchor: anchor, context: context).filter { !VirtualItems.isVirtual($0) }
        guard !items.isEmpty else { return }
        context.dragSource.beginDrag(of: items, from: self, event: event, isSecondaryButton: isSecondary, iconFrame: { controller.iconFrame(of: $0) },
                                     image: { controller.iconImage(of: $0.id) })
    }

    // MARK: Hover

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        hoverTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        guard !isLiveScrolling, NSEvent.pressedMouseButtons == 0 else { return }
        controller?.pointerMoved(to: point(of: event), modifiers: event.modifierFlags)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        controller?.pointerMoved(to: nil, modifiers: [])
    }

    /// Live scrolling suppresses hover and info tips (VIEW-143).
    func setLiveScrolling(_ scrolling: Bool) {
        isLiveScrolling = scrolling
        if scrolling { controller?.pointerMoved(to: nil, modifiers: []) }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let context, let controller else { return super.keyDown(with: event) }
        if hasMarkedText() {
            inputContext?.handleEvent(event)
            return
        }
        context.selection.cancelPendingRename()
        // ⇥ / ⇧⇥ move between the sections (PANE-040), then on to the next key view.
        if let chord = KeyChordTranslation.chord(for: event), chord.key == .tab, chord.modifiers.isSubset(of: [.shift]) {
            if !controller.moveToSection(forward: !chord.modifiers.contains(.shift)) {
                if chord.modifiers.contains(.shift) { window?.selectPreviousKeyView(self) } else { window?.selectNextKeyView(self) }
            }
            return
        }
        switch context.keys.handleKeyDown(event) {
        case .handled:
            return
        case .typing:
            interpretKeyEvents([event])
        case .ignored:
            nextResponder?.keyDown(with: event)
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
        controller?.firstResponderDidChange()
    }

    // MARK: NSTextInputClient (type-ahead, MENUS-G11)

    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        markedText = NSMutableAttributedString()
        let isRepeat = NSApp.currentEvent.map { $0.type == .keyDown && $0.isARepeat } ?? false
        context?.typeSelect.handle(text: text, isRepeat: isRepeat)
    }

    override func doCommand(by selector: Selector) {}

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let attributed = string as? NSAttributedString {
            markedText = NSMutableAttributedString(attributedString: attributed)
        } else {
            markedText = NSMutableAttributedString(string: string as? String ?? "")
        }
    }

    func unmarkText() { markedText = NSMutableAttributedString() }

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

    // MARK: Accessibility (A11Y-G010)

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityLabel() -> String? { controller?.accessibilityPageLabel }

    override func accessibilityChildren() -> [Any]? { controller?.accessibilitySections ?? [] }

    nonisolated override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        nonisolated(unsafe) var result: Any?
        MainActor.assumeIsolated {
            result = controller?.accessibilityElement(atScreenPoint: point) ?? self
        }
        return result
    }

    nonisolated override var accessibilityFocusedUIElement: Any? {
        nonisolated(unsafe) var result: Any?
        MainActor.assumeIsolated {
            result = controller?.accessibilityFocusedElement ?? self
        }
        return result
    }

    override func accessibilityPerformShowMenu() -> Bool {
        context?.menus.presentForFocusedItem(modifiers: [])
        return true
    }

    // MARK: Drops (PANE-041, MAC-G025)

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        controller?.dragUpdated(sender) ?? []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        autoscrollForDrag(sender)
        return controller?.dragUpdated(sender) ?? []
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        controller?.dragEnded()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        controller?.dragEnded()
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        controller?.performDrop(sender) ?? false
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        controller?.dragEnded()
    }

    override func wantsPeriodicDraggingUpdates() -> Bool { true }

    private func autoscrollForDrag(_ info: any NSDraggingInfo) {
        guard let scrollView = enclosingScrollView else { return }
        let clip = scrollView.contentView
        let delta = DragAutoscroll.delta(for: convert(info.draggingLocation, from: nil), in: clip.documentVisibleRect, horizontal: false)
        guard delta != .zero else { return }
        let maxY = max(0, frame.height - clip.bounds.height)
        let target = NSPoint(x: clip.bounds.minX, y: min(max(0, clip.bounds.minY + delta.dy), maxY))
        guard target != clip.bounds.origin else { return }
        clip.scroll(to: target)
        scrollView.reflectScrolledClipView(clip)
    }

    /// Outlines an area as the drop target (the Quick access section when a folder is pinned).
    func setDropHighlight(_ rect: NSRect?) {
        guard let rect else {
            dropHighlightLayer.removeFromSuperlayer()
            return
        }
        wantsLayer = true
        if dropHighlightLayer.superlayer == nil { layer?.addSublayer(dropHighlightLayer) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dropHighlightLayer.zPosition = 999
        dropHighlightLayer.fillColor = nil
        dropHighlightLayer.lineWidth = 2
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dropHighlightLayer.strokeColor = Theme.dropTargetBorder.cgColor
        }
        dropHighlightLayer.path = CGPath(roundedRect: rect.insetBy(dx: -4, dy: -4), cornerWidth: 6, cornerHeight: 6, transform: nil)
        CATransaction.commit()
    }

    /// Shows the insertion mark of a pin being reordered (PANE-041).
    func setInsertionMark(_ rect: NSRect?) {
        guard let rect else {
            insertionLayer.removeFromSuperlayer()
            return
        }
        wantsLayer = true
        if insertionLayer.superlayer == nil { layer?.addSublayer(insertionLayer) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        insertionLayer.zPosition = 1_000
        effectiveAppearance.performAsCurrentDrawingAppearance {
            insertionLayer.backgroundColor = Theme.dropTargetBorder.cgColor
        }
        insertionLayer.cornerRadius = 1.5
        insertionLayer.frame = rect
        CATransaction.commit()
    }

    /// The insertion mark's frame (tests).
    var insertionMarkFrame: NSRect? { insertionLayer.superlayer == nil ? nil : insertionLayer.frame }

    // MARK: Quick Look panel control (MAC-G003)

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

extension HomeDocumentView: @preconcurrency NSServicesMenuRequestor {
    /// The URLs a service receives: the selected entries' files.
    var servicesURLs: [URL] { ServicesRequestor.urls(of: controller?.context?.tab).filter { $0.isFileURL } }

    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        ServicesRequestor.write(servicesURLs, to: pboard, types: types)
    }

    /// A photo, scan or sketch from Continuity Camera (CMD-273).
    func readSelection(from pboard: NSPasteboard) -> Bool {
        ContinuityCameraImport.read(from: pboard, into: controller?.context?.tab)
    }
}
