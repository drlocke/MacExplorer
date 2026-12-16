import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import QuickLookUI

/// The document view of the Gallery: it takes every click, key, gesture and drag of the grid and
/// hands them to the shared controllers through the ``GalleryViewController`` surface (the
/// Windows click model, rubber band, type-ahead through the text-input client, context menus,
/// drags out, ⌘-scroll and pinch zoom), shows the tooltips "name · date · dimensions" and is
/// the grid's accessibility container (``GalleryAccessibility``).
@MainActor
final class GalleryDocumentView: NSView, NSTextInputClient, NSViewToolTipOwner {
    /// The Gallery.
    weak var controller: GalleryViewController?
    private var markedText = NSMutableAttributedString()
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isLiveScrolling = false
    private var toolTipIndices: [NSView.ToolTipTag: Int] = [:]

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

    private func point(of event: NSEvent) -> NSPoint { convert(event.locationInWindow, from: nil) }

    // MARK: Focus ring (A11Y-G048)

    /// AppKit draws the system focus ring of the first responder around this mask: the
    /// thumbnail with keyboard focus (shaped like it), nothing while no thumbnail shows focus.
    override var focusRingMaskBounds: NSRect {
        guard window?.firstResponder === self else { return .zero }
        return controller?.focusRingShape?.bounds ?? .zero
    }

    override func drawFocusRingMask() {
        controller?.focusRingShape?.fill()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // The rename editor takes its own clicks; everything else is the grid's.
        var view: NSView? = hit
        while let current = view, current !== self {
            if current is NSTextView || current is FileNameTextField { return hit }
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
        let items = ItemPointerTracking.draggedItems(anchor: anchor, context: context)
        guard !items.isEmpty else { return }
        context.dragSource.beginDrag(of: items, from: self, event: event, isSecondaryButton: isSecondary, iconFrame: { controller.iconFrame(of: $0) },
                                     image: { controller.iconImage(of: $0.id) })
    }

    // MARK: Zoom (PANE-061)

    override func scrollWheel(with event: NSEvent) {
        guard let controller else { return super.scrollWheel(with: event) }
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command) {
            controller.zoomGestures.scrollWheel(event, at: point(of: event))
            return
        }
        super.scrollWheel(with: event)
    }

    override func magnify(with event: NSEvent) {
        guard let controller else { return super.magnify(with: event) }
        controller.zoomGestures.magnify(event, at: point(of: event))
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

    /// Live scrolling suppresses hover (VIEW-143).
    func setLiveScrolling(_ scrolling: Bool) {
        isLiveScrolling = scrolling
        if scrolling { controller?.pointerMoved(to: nil, modifiers: []) }
    }

    // MARK: Tooltips

    /// Registers a tooltip rectangle per realized thumbnail.
    func updateToolTips() {
        removeAllToolTips()
        toolTipIndices = [:]
        guard let controller else { return }
        for (index, frame) in controller.realizedItems {
            let tag = addToolTip(frame, owner: self, userData: nil)
            toolTipIndices[tag] = index
        }
    }

    nonisolated func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        MainActor.assumeIsolated {
            guard let index = toolTipIndices[tag] else { return "" }
            return controller?.toolTip(forItemAt: index) ?? ""
        }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        guard let context else { return super.keyDown(with: event) }
        if hasMarkedText() {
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

    // MARK: Accessibility (A11Y-G005)

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .list }

    override func accessibilitySubrole() -> NSAccessibility.Subrole? { GridAccessibilityNames.collectionList }

    override func accessibilityLabel() -> String? { controller?.accessibility.containerLabel }

    override func accessibilityValue() -> Any? { controller?.accessibility.containerValue }

    override func accessibilityChildren() -> [Any]? { controller?.accessibility.children() ?? [] }

    override func accessibilityVisibleChildren() -> [Any]? { controller?.accessibility.visibleChildren() ?? [] }

    override func accessibilitySelectedChildren() -> [Any]? { controller?.accessibility.selectedChildren() ?? [] }

    override func setAccessibilitySelectedChildren(_ accessibilitySelectedChildren: [Any]?) {
        controller?.accessibility.setSelectedChildren(accessibilitySelectedChildren ?? [])
    }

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

    // MARK: Quick Look panel control (MAC-G003, PANE-067)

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

extension GalleryDocumentView: @preconcurrency NSServicesMenuRequestor {
    /// The URLs a service receives: the selected pictures.
    var servicesURLs: [URL] { ServicesRequestor.urls(of: controller?.context?.tab) }

    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        ServicesRequestor.write(servicesURLs, to: pboard, types: types)
    }

    /// A photo, scan or sketch from Continuity Camera (CMD-273).
    func readSelection(from pboard: NSPasteboard) -> Bool {
        ContinuityCameraImport.read(from: pboard, into: controller?.context?.tab)
    }
}
