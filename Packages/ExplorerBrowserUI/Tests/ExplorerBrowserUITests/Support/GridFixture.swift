import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// Helpers of the collection-layout tests: switching layouts, finding item views and points,
/// and synthesized keys and clicks on the collection view.
extension BrowserFixture {
    /// The active collection layout.
    var grid: IconGridViewController? { controller?.activeLayout as? IconGridViewController }

    /// The collection view of the active collection layout.
    var collection: ItemCollectionView {
        guard let grid else { preconditionFailure("no collection layout") }
        return grid.collectionView
    }

    /// Opens a folder in a layout and waits until the collection layout shows it.
    @discardableResult
    func openGrid(_ relativePath: String, layout: ViewLayout, size: NSSize = NSSize(width: 900, height: 600), loadTimeout: Duration = BrowserFixture.loadTimeout,
                  configure: (inout ViewSettings) -> Void = { _ in }) async throws -> IconGridViewController {
        try await open(relativePath, size: size, loadTimeout: loadTimeout)
        try await switchLayout(layout, timeout: loadTimeout, configure: configure)
        guard let grid else { throw FixtureError.missingTab }
        return grid
    }

    /// Switches the tab's layout and waits for the new layout controller.
    func switchLayout(_ layout: ViewLayout, timeout: Duration = BrowserFixture.loadTimeout, configure: (inout ViewSettings) -> Void = { _ in }) async throws {
        tab.updateView { settings in
            settings.setLayout(layout)
            configure(&settings)
        }
        let family = BrowserLayoutFamily(layout)
        try await eventuallyOnMain(timeout: timeout, "layout \(layout) is installed") {
            self.controller?.layoutFamily == family && (family == .details || self.grid?.presentation.style == GridStyle(layout: layout,
                iconSize: self.tab.viewSettings.iconSize, labelPosition: self.tab.viewSettings.labelPosition))
        }
        await settleGrid()
    }

    /// Lets the collection view lay out its items.
    func settleGrid() async {
        await settle()
        grid?.collectionView.layoutSubtreeIfNeeded()
        await settle()
        grid?.collectionView.layoutSubtreeIfNeeded()
    }

    /// Makes the collection view the first responder.
    func focusGrid() {
        hostWindow?.makeFirstResponder(collection)
    }

    /// The realized view of an item by name.
    func gridView(_ name: String) -> GridItemView? {
        guard let grid, let position = grid.position(of: rowID(name)) else { return nil }
        return grid.view(at: position)
    }

    /// The frame of an item in collection-view coordinates.
    func gridFrame(_ name: String) -> NSRect? {
        guard let grid, let position = grid.position(of: rowID(name)) else { return nil }
        return grid.frame(atPosition: position)
    }

    /// The centre of an item's icon in collection-view coordinates.
    func gridIconPoint(_ name: String) -> NSPoint? {
        guard let view = gridView(name) else { return nil }
        let frame = collection.convert(view.iconFrame, from: view)
        return NSPoint(x: frame.midX, y: frame.midY)
    }

    /// A point on an item's name text.
    func gridNamePoint(_ name: String) -> NSPoint? {
        guard let view = gridView(name) else { return nil }
        let frame = collection.convert(view.nameTextFrame, from: view)
        return NSPoint(x: frame.minX + min(6, frame.width / 2), y: frame.midY)
    }

    /// Sends a key to the collection view.
    func pressGrid(_ keyCode: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = []) {
        collection.keyDown(with: key(keyCode, characters, modifiers: modifiers))
    }

    /// A mouse event at a point of the collection view.
    func gridMouse(_ type: NSEvent.EventType, at point: NSPoint, modifiers: NSEvent.ModifierFlags = [], clickCount: Int = 1,
                   timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent {
        let windowPoint = collection.convert(point, to: nil)
        guard let event = NSEvent.mouseEvent(with: type, location: windowPoint, modifierFlags: modifiers, timestamp: timestamp,
                                             windowNumber: hostWindow?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clickCount,
                                             pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1) else {
            preconditionFailure("mouse event")
        }
        return event
    }

    /// Clicks (down and up) at a point of the collection view.
    func clickGrid(at point: NSPoint, modifiers: NSEvent.ModifierFlags = [], clickCount: Int = 1,
                   timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        NSApplication.shared.postEvent(gridMouse(.leftMouseUp, at: point, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp + 0.01), atStart: false)
        collection.mouseDown(with: gridMouse(.leftMouseDown, at: point, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp))
    }

    /// The names of the items at the positions, in display order.
    func names(of positions: [GridPosition]) -> [String] {
        positions.compactMap { grid?.item(at: $0)?.name }
    }
}

/// Arrow, page and navigation keys.
enum GridKey {
    static let up: (UInt16, String) = (0x7E, "\u{F700}")
    static let down: (UInt16, String) = (0x7D, "\u{F701}")
    static let left: (UInt16, String) = (0x7B, "\u{F702}")
    static let right: (UInt16, String) = (0x7C, "\u{F703}")
    static let home: (UInt16, String) = (0x73, "\u{F729}")
    static let end: (UInt16, String) = (0x77, "\u{F72B}")
    static let pageUp: (UInt16, String) = (0x74, "\u{F72C}")
    static let pageDown: (UInt16, String) = (0x79, "\u{F72D}")
}

extension BrowserFixture {
    /// Presses a navigation key (with the function flag AppKit sets for arrows).
    func pressGrid(_ key: (UInt16, String), _ modifiers: NSEvent.ModifierFlags = []) {
        pressGrid(key.0, key.1, modifiers: modifiers.union(.function))
    }
}
