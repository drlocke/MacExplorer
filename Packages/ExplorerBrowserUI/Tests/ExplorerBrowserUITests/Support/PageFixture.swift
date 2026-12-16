import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// Helpers of the special-page tests: scripted providers for virtual locations and picture
/// items with dates and dimensions.
extension BrowserFixture {
    /// Serves `location` from a scripted provider (it wins over the app's own provider).
    @discardableResult
    func serve(_ location: Location, items: [FileItem], sections: [LocationSection] = [],
               capabilities: LocationCapabilities = LocationCapabilities(canCreateItems: false, canPaste: false, dropBehavior: .refuse,
                                                                          supportsHiddenItems: false, hasSections: false,
                                                                          itemsComeFromSeveralFolders: true)) -> FakeLocationProvider {
        let provider = FakeLocationProvider(identifier: "test." + location.identityKey, capabilities: capabilities) { $0.isSameLocation(as: location) }
        provider.itemsByLocation[location.identityKey] = items
        if !sections.isEmpty { provider.sectionsByLocation[location.identityKey] = sections }
        app.locationProviders.register(provider, priority: 50)
        return provider
    }

    /// A picture (or video) item under home with a date taken and pixel dimensions.
    func picture(_ name: String, in folder: String = "Pictures", taken: Date, width: Int = 4_000, height: Int = 3_000, video: Bool = false) -> FileItem {
        let url = URL(filePath: home + "/" + folder + "/" + name)
        var extra: [PropertyKey: PropertyValue] = [.dimensions: .dimensions(width: width, height: height)]
        extra[video ? .mediaCreated : .dateTaken] = .date(taken)
        let item = FileItem(url: url, kind: .file, contentType: video ? .quickTimeMovie : .jpeg, typeDescription: video ? "QuickTime movie" : "JPEG image",
                            size: 2_000_000, dateCreated: taken, dateModified: taken, extra: extra)
        fileSystem.add(item)
        return item
    }

    /// A date in the Gregorian calendar (noon, the current time zone).
    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: hour)) ?? Date()
    }

    /// The active Gallery page.
    var gallery: GalleryViewController? { controller?.activeLayout as? GalleryViewController }

    /// The active Home page.
    var homePage: HomeViewController? { controller?.activeLayout as? HomeViewController }

    /// A key event sent to a view.
    func press(_ key: (UInt16, String), modifiers: NSEvent.ModifierFlags = [], in view: NSView) {
        view.keyDown(with: self.key(key.0, key.1, modifiers: modifiers.union(.function)))
    }

    /// A mouse event at a point of a view.
    func mouse(_ type: NSEvent.EventType, at point: NSPoint, in view: NSView, modifiers: NSEvent.ModifierFlags = [], clickCount: Int = 1,
               timestamp: TimeInterval = ProcessInfo.processInfo.systemUptime) -> NSEvent {
        let windowPoint = view.convert(point, to: nil)
        guard let event = NSEvent.mouseEvent(with: type, location: windowPoint, modifierFlags: modifiers, timestamp: timestamp,
                                             windowNumber: hostWindow?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: clickCount,
                                             pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1) else {
            preconditionFailure("mouse event")
        }
        return event
    }

    /// Clicks (down and up) at a point of a view.
    func click(at point: NSPoint, in view: NSView, modifiers: NSEvent.ModifierFlags = [], clickCount: Int = 1) {
        let timestamp = ProcessInfo.processInfo.systemUptime
        NSApplication.shared.postEvent(mouse(.leftMouseUp, at: point, in: view, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp + 0.01), atStart: false)
        view.mouseDown(with: mouse(.leftMouseDown, at: point, in: view, modifiers: modifiers, clickCount: clickCount, timestamp: timestamp))
    }
}
