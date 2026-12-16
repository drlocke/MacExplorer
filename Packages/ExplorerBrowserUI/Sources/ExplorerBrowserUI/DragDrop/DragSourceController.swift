import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// A drag that started in a MacExplorer item view.
struct OwnDrag {
    /// The dragged items (the normalized selection, VIEWS-G235).
    var items: [FileItem]
    /// The drag started with the secondary mouse button (the drop menu asks, OPS-025).
    var isSecondaryButton: Bool
    /// The tab the drag came from.
    var sourceTabID: UUID
}

/// The drags MacExplorer's item views started, keyed by the dragging session's sequence number
/// (drop targets recognize their own drags and the secondary-button flag).
@MainActor
enum OwnDragRegistry {
    private static var drags: [Int: OwnDrag] = [:]

    /// Records a started drag.
    static func register(_ drag: OwnDrag, sequenceNumber: Int) {
        drags[sequenceNumber] = drag
    }

    /// The own drag of a session, `nil` for drags from other apps.
    static func drag(sequenceNumber: Int) -> OwnDrag? {
        drags[sequenceNumber]
    }

    /// Forgets a drag that ended.
    static func remove(sequenceNumber: Int) {
        drags[sequenceNumber] = nil
    }
}

/// Drags out of the item views (OPS-034, OPS-036, OPS-037, A11Y-G062).
///
/// - One `NSDraggingItem` per item of the normalized selection: a file URL, or a file promise
///   for archive entries (``DragPasteboard/draggingWriters(for:)``, DEV-081) and for files of
///   cameras and phones (DEV-028); MacExplorer never deletes sources after a drop elsewhere (the
///   target moves).
/// - The image is the stack of the items' icons with the system count badge (`.pile`); a refused
///   drop slides back.
/// - The source mask is copy, move, link, generic and delete for other apps and every operation
///   inside MacExplorer; a drag starts after the pointer moved 4 pt (``InteractionTiming``).
/// - A drag that ends without a drop reverts the window's spring-loading session (NAV-G010); ⎋
///   cancels it (the system ends the session with no operation).
@MainActor
final class DragSourceController: NSObject, NSDraggingSource {
    private unowned let context: BrowserContext
    /// The session of the running drag.
    private(set) weak var session: NSDraggingSession?
    /// The items of the running drag.
    private(set) var draggedItems: [FileItem] = []
    /// The pasteboard writers of the last drag (tests).
    private(set) var lastWriters: [any NSPasteboardWriting] = []

    init(context: BrowserContext) {
        self.context = context
    }

    /// The operations offered to a destination.
    static func sourceMask(for dragContext: NSDraggingContext) -> NSDragOperation {
        switch dragContext {
        case .outsideApplication: [.copy, .move, .link, .generic, .delete]
        default: .every
        }
    }

    /// The dragging items of `items`: writers from the Model and the icon frames of the view.
    func draggingItems(for items: [FileItem], in view: NSView, iconFrame: (ItemID) -> NSRect?, image: (FileItem) -> NSImage?) -> [NSDraggingItem] {
        let pasteboard = context.app.dragPasteboard
        var writers = pasteboard.draggingWriters(for: items)
        // Files of a camera or phone are promised: the receiver gets the original file,
        // downloaded when it asks (DEV-028).
        for (index, item) in items.enumerated() where writers.indices.contains(index) {
            if let promise = pasteboard.promiseProvider(forDeviceFile: item) { writers[index] = promise }
        }
        lastWriters = writers
        let scale = CGFloat(DropDescriptionHUDLayout(pointerFactor: context.environment.accessibility.pointerSizeFactor,
                                                     dragLabelSize: context.environment.accessibility.dragLabelSize).countBadgeScale)
        let fallback = iconFrame(items.first?.id ?? ItemID(rawValue: "")) ?? NSRect(x: 0, y: 0, width: 16, height: 16)
        return zip(items, writers).map { item, writer in
            let draggingItem = NSDraggingItem(pasteboardWriter: writer)
            let frame = iconFrame(item.id) ?? fallback
            let icon = image(item) ?? NSWorkspace.shared.icon(for: item.contentType ?? .data)
            let side = max(frame.width, frame.height) * max(1, min(scale, 2))
            let imageFrame = NSRect(x: frame.midX - side / 2, y: frame.midY - side / 2, width: side, height: side)
            draggingItem.setDraggingFrame(imageFrame, contents: icon)
            return draggingItem
        }
    }

    /// Starts dragging `items` from `view` for the mouse event that crossed the threshold.
    @discardableResult
    func beginDrag(of items: [FileItem], from view: NSView, event: NSEvent, isSecondaryButton: Bool, iconFrame: (ItemID) -> NSRect?,
                   image: (FileItem) -> NSImage?) -> NSDraggingSession? {
        guard !items.isEmpty else { return nil }
        context.infoTips.hide()
        context.selection.dragDidStart()
        let draggingItems = draggingItems(for: items, in: view, iconFrame: iconFrame, image: image)
        let session = view.beginDraggingSession(with: draggingItems, event: event, source: self)
        session.draggingFormation = .pile
        session.animatesToStartingPositionsOnCancelOrFail = true
        self.session = session
        draggedItems = items
        OwnDragRegistry.register(OwnDrag(items: items, isSecondaryButton: isSecondaryButton, sourceTabID: context.tab.id),
                                 sequenceNumber: session.draggingSequenceNumber)
        return session
    }

    // MARK: NSDraggingSource

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor dragContext: NSDraggingContext) -> NSDragOperation {
        Self.sourceMask(for: dragContext)
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        OwnDragRegistry.remove(sequenceNumber: session.draggingSequenceNumber)
        draggedItems = []
        context.environment.dropDescription.hide()
        if operation.isEmpty, let spring = context.tab.window?.spring, spring.isActive {
            spring.dragEnded(acceptedIn: nil)
        }
    }
}
