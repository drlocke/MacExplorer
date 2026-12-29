import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import Quartz

/// The outline view of the navigation pane (PANE-022, PANE-023, PANE-024, PANE-027, PANE-039,
/// MENUS-G13): routes keys to the pane's commands before AppKit's defaults, opens rows in new
/// tabs on ⌘-click and middle-click without changing the selection, tracks the hovered row
/// (⏏ buttons, status glyphs, hover triangles), springs rows open during drags and gives
/// volume drags the alias operation.
@MainActor
final class NavigationOutlineView: NSOutlineView, NSSpringLoadingDestination {
    /// The owner.
    weak var controller: NavigationPaneViewController?
    /// The row under the pointer, -1 for none.
    private(set) var hoveredRow = -1 {
        didSet { if hoveredRow != oldValue { controller?.hoveredRowChanged(from: oldValue, to: hoveredRow) } }
    }
    /// Whether the pointer is over the pane (hover triangles, PANE-019).
    private(set) var isPointerInside = false {
        didSet { if isPointerInside != oldValue { controller?.hoverOrFocusChanged() } }
    }
    /// The volume rows being dragged (they drop as aliases, PANE-039).
    var draggedVolume = false

    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        isPointerInside = true
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        isPointerInside = true
        hoveredRow = row(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        isPointerInside = false
        hoveredRow = -1
    }

    /// Sets the hovered row directly (tests).
    func setHover(row: Int, inside: Bool) {
        isPointerInside = inside
        hoveredRow = row
    }

    // MARK: Focus

    /// Whether the tree has keyboard focus (set while AppKit still changes the first responder,
    /// so the triangles follow at once, PANE-019).
    private(set) var hasKeyboardFocus = false

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            hasKeyboardFocus = true
            controller?.hoverOrFocusChanged()
            // An open Quick Look panel follows the focus into the tree (MAC-G001).
            controller?.quickLookControlMayHaveMoved()
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned {
            hasKeyboardFocus = false
            controller?.hoverOrFocusChanged()
        }
        return resigned
    }

    // MARK: Keys

    override func keyDown(with event: NSEvent) {
        if controller?.handleKeyDown(event) == true { return }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if window?.firstResponder === self, controller?.handleKeyEquivalent(event) == true { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if controller?.cancelRunningExpansion() == true { return }
        super.cancelOperation(sender)
    }

    /// Select All (⌘A) selects the items of the open folder, as the Finder does: the tree has
    /// single selection, so AppKit's own Select All would do nothing (Explorer ignores Ctrl+A here).
    override func selectAll(_ sender: Any?) {
        if controller?.selectAllItems() != true { super.selectAll(sender) }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(selectAll(_:)), let controller { return controller.canSelectAllItems }
        return super.validateUserInterfaceItem(item)
    }

    /// No show/hide button of AppKit in the headings: they have their own
    /// (`NavigationHeadingView.disclosureButton`).
    override func makeView(withIdentifier identifier: NSUserInterfaceItemIdentifier, owner: Any?) -> NSView? {
        guard identifier != NSOutlineView.showHideButtonIdentifier else { return nil }
        return super.makeView(withIdentifier: identifier, owner: owner)
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let clicked = row(at: point)
        let flags = event.modifierFlags.chromeRelevant
        // ⌃-click is a secondary click (A11Y-G113): AppKit asks `menu(for:)` first (which shows
        // the row's menu) and then delivers the mouse-down, which must neither select nor open
        // the row.
        if flags.contains(.control) {
            if menuEventTimestamp != event.timestamp { controller?.showContextMenu(forRow: clicked, invocation: .mouse(event)) }
            menuEventTimestamp = nil
            return
        }
        // ⌘-click opens a new tab, ⌥⌘-click a new window; the selection stays (PANE-024).
        if clicked >= 0, flags.contains(.command), !isOnDisclosure(point, row: clicked) {
            controller?.openRow(clicked, gesture: flags.contains(.option) ? .openInNewWindow : .commandClick, modifiers: CommandModifiers(flags))
            return
        }
        // ⌥-click on a tag row opens its view in a new window (MAC-G020).
        if clicked >= 0, flags == [.option], controller?.opensNewWindowOnOptionClick(row: clicked) == true {
            controller?.openRow(clicked, gesture: .openInNewWindow, modifiers: CommandModifiers(flags))
            return
        }
        controller?.notePointerSelection()
        super.mouseDown(with: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseUp(with: event)
            return
        }
        let clicked = row(at: convert(event.locationInWindow, from: nil))
        guard clicked >= 0 else { return }
        controller?.openRow(clicked, gesture: .middleClick, modifiers: CommandModifiers(event.modifierFlags))
    }

    override func otherMouseDown(with event: NSEvent) {
        if event.buttonNumber == 2 { return }
        super.otherMouseDown(with: event)
    }

    private func isOnDisclosure(_ point: NSPoint, row: Int) -> Bool {
        frameOfOutlineCell(atRow: row).insetBy(dx: -4, dy: 0).contains(point)
    }

    /// The event whose menu `menu(for:)` showed (its ⌃-mouse-down follows and does nothing).
    private var menuEventTimestamp: TimeInterval?

    override func menu(for event: NSEvent) -> NSMenu? {
        let clicked = row(at: convert(event.locationInWindow, from: nil))
        menuEventTimestamp = event.timestamp
        controller?.showContextMenu(forRow: clicked, invocation: .mouse(event))
        return nil
    }

    override func accessibilityPerformShowMenu() -> Bool {
        controller?.showContextMenuForSelection()
        return true
    }

    // MARK: Quick Look panel control (MAC-G001)

    // The panel calls these on the main thread while the tree is in the responder chain: the
    // panel then shows the focused row's folder.
    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { controller != nil }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let panel, let controller else { return }
            controller.quickLook.takeControl(of: panel)
            controller.quickLookSelectionChanged()
        }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            guard let panel else { return }
            controller?.quickLook.releaseControl(of: panel)
        }
    }

    // MARK: Drag sources (PANE-039)

    override func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        if draggedVolume { return context == .withinApplication ? [.link, .copy] : .link }
        return context == .withinApplication ? [.move, .copy, .link, .generic] : [.copy, .link, .generic, .move]
    }

    // MARK: Spring-loading (PANE-027)

    private var springRow = -1

    func springLoadingEntered(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        springRow = row(at: convert(draggingInfo.draggingLocation, from: nil))
        return controller?.springOptions(forRow: springRow, info: draggingInfo) ?? []
    }

    func springLoadingUpdated(_ draggingInfo: any NSDraggingInfo) -> NSSpringLoadingOptions {
        let current = row(at: convert(draggingInfo.draggingLocation, from: nil))
        if current != springRow {
            // A new row restarts the system delay.
            springRow = current
            draggingInfo.resetSpringLoading()
        }
        return controller?.springOptions(forRow: current, info: draggingInfo) ?? []
    }

    func springLoadingActivated(_ activated: Bool, draggingInfo: any NSDraggingInfo) {
        guard activated else { return }
        controller?.springActivate(row: row(at: convert(draggingInfo.draggingLocation, from: nil)))
    }

    func springLoadingHighlightChanged(_ draggingInfo: any NSDraggingInfo) {}

    func springLoadingExited(_ draggingInfo: any NSDraggingInfo) {
        springRow = -1
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        super.draggingExited(sender)
        controller?.dragLeftPane()
    }

    override func draggingEnded(_ sender: any NSDraggingInfo) {
        // AppKit implements draggingEnded(_:) on no view class on macOS 27 (it is an optional
        // NSDraggingDestination method), so an unconditional super call ends the app with
        // "unrecognized selector" when a drag over the pane ends.
        if NSOutlineView.instancesRespond(to: #selector(NSOutlineView.draggingEnded(_:))) { super.draggingEnded(sender) }
        controller?.dragEnded()
    }
}

// MARK: - Services (MAC-G092)

/// The navigation outline is a Services requestor like the item views: for file URLs,
/// `NSFilenamesPboardType` and strings when a service returns nothing, it hands the folder of
/// the row the context menu belongs to (else the selected row) to the service.
extension NavigationOutlineView: @preconcurrency NSServicesMenuRequestor {
    /// The legacy file-name type many services still declare.
    static let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
    /// The send types the outline provides.
    static let servicesSendTypes: [NSPasteboard.PasteboardType] = [.fileURL, filenamesType, .string]

    /// The folders a service receives: the clicked row's (context menu) or the selected row's
    /// folder; virtual rows (Home, This Mac, tags …) give none.
    var servicesURLs: [URL] {
        let index = clickedRow >= 0 ? clickedRow : selectedRow
        guard index >= 0, let node = controller?.node(atRow: index), let url = node.location?.folderURL, url.isFileURL else { return [] }
        return [url]
    }

    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if returnType == nil, let sendType, Self.servicesSendTypes.contains(sendType), !servicesURLs.isEmpty { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        let urls = servicesURLs
        let wanted = types.filter(Self.servicesSendTypes.contains)
        guard let first = urls.first, !wanted.isEmpty else { return false }
        // One item with every requested type: the URL, the legacy path list and the path text.
        let paths = urls.map { Location.normalizedPath($0.path(percentEncoded: false)) }
        let item = NSPasteboardItem()
        var wrote = false
        if wanted.contains(.fileURL) { wrote = item.setString(first.absoluteString, forType: .fileURL) || wrote }
        if wanted.contains(Self.filenamesType) { wrote = item.setPropertyList(paths, forType: Self.filenamesType) || wrote }
        if wanted.contains(.string) { wrote = item.setString(paths.joined(separator: "\n"), forType: .string) || wrote }
        guard wrote else { return false }
        pboard.clearContents()
        return pboard.writeObjects([item])
    }

    func readSelection(from pboard: NSPasteboard) -> Bool { false }
}
