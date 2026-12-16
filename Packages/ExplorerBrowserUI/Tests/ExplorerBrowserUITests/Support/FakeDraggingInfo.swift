import AppKit
import Foundation

/// A dragging session for drop-target tests: a private pasteboard with file URLs, a source
/// operation mask and a location in window coordinates.
@MainActor
final class FakeDraggingInfo: NSObject, NSDraggingInfo {
    let pasteboard: NSPasteboard
    var location: NSPoint
    var mask: NSDragOperation
    var sequence: Int
    weak var window: NSWindow?
    var source: Any?
    private(set) var springResets = 0

    init(urls: [URL], location: NSPoint = .zero, mask: NSDragOperation = .every, sequence: Int = Int.random(in: 1_000_000...9_000_000),
         window: NSWindow? = nil, source: Any? = nil) {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("MacExplorerTests-drag-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        self.location = location
        self.mask = mask
        self.sequence = sequence
        self.window = window
        self.source = source
    }

    /// Releases the private pasteboard.
    func release() {
        pasteboard.releaseGlobally()
    }

    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { mask }
    var draggingLocation: NSPoint { location }
    var draggedImageLocation: NSPoint { location }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { pasteboard }
    var draggingSource: Any? { source }
    var draggingSequenceNumber: Int { sequence }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() { springResets += 1 }
}
