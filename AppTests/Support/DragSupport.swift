import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import Foundation
import Testing
@testable import MacExplorer

/// A drag of file URLs on a private pasteboard (never the general or the real drag pasteboard),
/// handed to drop targets the way AppKit hands them a drag session.
final class TestDraggingInfo: NSObject, NSDraggingInfo {
    let pasteboard: NSPasteboard
    var location: NSPoint
    var mask: NSDragOperation
    let sequence: Int
    weak var window: NSWindow?

    /// A drag of `urls` at `location` (window coordinates of `window`).
    init(urls: [URL], location: NSPoint = .zero, mask: NSDragOperation = .every, window: NSWindow? = nil) {
        pasteboard = NSPasteboard(name: NSPasteboard.Name("MacExplorerAppTests-drag-\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.writeObjects(urls.map { $0 as NSURL })
        self.location = location
        self.mask = mask
        sequence = Int.random(in: 1_000_000...9_000_000)
        self.window = window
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
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { sequence }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    func enumerateDraggingItems(options enumOpts: NSDraggingItemEnumerationOptions = [], for view: NSView?, classes classArray: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any] = [:],
                                using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}

extension AppTestFixture {
    /// The Details outline view of a tab's browser view.
    func detailsOutline(of tab: TabModel) throws -> NSOutlineView {
        let browser = try #require(tab.browserView as? BrowserViewController)
        browser.view.layoutSubtreeIfNeeded()
        return try #require(Self.firstSubview(of: NSOutlineView.self, in: browser.view), "the tab shows Details")
    }

    /// The first view of a class below `view`, depth first.
    static func firstSubview<View: NSView>(of type: View.Type, in view: NSView) -> View? {
        for subview in view.subviews {
            if let match = subview as? View { return match }
            if let match = firstSubview(of: type, in: subview) { return match }
        }
        return nil
    }

    /// The centre of an item's row in window coordinates (its accessibility element: a view, or a
    /// virtual element with a screen frame).
    func windowPoint(of url: URL, in tab: TabModel, window: NSWindow) throws -> NSPoint {
        let browser = try #require(tab.browserView as? BrowserViewController)
        let element = try #require(browser.accessibilityElement(for: ItemID(url: url)), "\(url.lastPathComponent) is shown")
        if let view = element as? NSView {
            return view.convert(NSPoint(x: min(40, view.bounds.midX), y: view.bounds.midY), to: nil)
        }
        let frame = window.convertFromScreen((element as? any NSAccessibilityProtocol)?.accessibilityFrame() ?? .zero)
        return NSPoint(x: frame.minX + min(40, frame.width / 2), y: frame.midY)
    }

    /// The text of a window's status bar selection field: the selection, a transient message or
    /// the drop description of a hovering drag (OPS-024).
    func statusBarSelectionText(of window: WindowModel) throws -> String {
        let controller = try assembly(of: window).controller
        let fields = Self.subviews(of: NSTextField.self, in: controller.panes.statusBar)
        return fields.first { $0.accessibilityIdentifier() == "statusBar.selection" }?.stringValue ?? ""
    }

    /// Every view of a class below `view`.
    static func subviews<View: NSView>(of type: View.Type, in view: NSView) -> [View] {
        view.subviews.flatMap { subview in ((subview as? View).map { [$0] } ?? []) + subviews(of: type, in: subview) }
    }
}
