import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// Share pickers and named sharing services (`share.share`, `share.shareMenu`, D-12 "Teilen")
/// anchored to the browser window a command came from.
///
/// The picker is anchored to the anchor's rectangle (window coordinates) or, without one, to a
/// small rectangle at the top centre of the window's content area below the chrome. Named
/// services accept `NSSharingService.Name` raw values (`com.apple.share.AirDrop.send`) and the
/// short names `airDrop`, `mail` and `messages`.
final class SharingServicePresenter: NSObject, SharingPresenting, NSSharingServicePickerDelegate {
    /// Finds the `NSWindow` of a window model (the window factory's registry).
    private let windowLookup: (UUID?) -> NSWindow?
    /// The picker shown last (kept alive while it is on screen; tests read it).
    private(set) var currentPicker: NSSharingServicePicker?
    /// Whether pickers are shown (off in tests: the picker is created and recorded only).
    var showsPickers = true

    /// A presenter over the app's browser windows.
    init(windowLookup: @escaping (UUID?) -> NSWindow?) {
        self.windowLookup = windowLookup
    }

    func share(_ items: [URL], anchor: SharingAnchor) {
        guard !items.isEmpty else { return }
        let picker = NSSharingServicePicker(items: items.map { $0 as NSURL })
        picker.delegate = self
        currentPicker = picker
        guard showsPickers, let window = windowLookup(anchor.windowID), let view = window.contentView else { return }
        let rect = Self.anchorRect(anchor.rect, in: view)
        picker.show(relativeTo: rect, of: view, preferredEdge: .minY)
    }

    func share(_ items: [URL], serviceName: String, anchor: SharingAnchor) {
        guard !items.isEmpty, let service = Self.service(named: serviceName) else {
            Log.app.error("No sharing service \(serviceName, privacy: .public)")
            return
        }
        guard service.canPerform(withItems: items) else {
            Log.app.notice("Sharing service \(serviceName, privacy: .public) cannot share these items")
            return
        }
        service.perform(withItems: items)
    }

    /// The service of a name: short names first, then `NSSharingService.Name` raw values.
    static func service(named name: String) -> NSSharingService? {
        let known: [String: NSSharingService.Name] = ["airdrop": .sendViaAirDrop, "mail": .composeEmail, "messages": .composeMessage]
        let serviceName = known[name.lowercased()] ?? NSSharingService.Name(name)
        return NSSharingService(named: serviceName)
    }

    /// The picker's anchor in the view: the given window rectangle converted, else a 1-pt
    /// rectangle at the top centre of the content area below the chrome.
    static func anchorRect(_ windowRect: CGRect?, in view: NSView) -> NSRect {
        if let windowRect { return view.convert(windowRect, from: nil) }
        let bounds = view.bounds
        let y = view.isFlipped ? min(120, bounds.height / 3) : max(bounds.height - 120, bounds.height * 2 / 3)
        return NSRect(x: bounds.midX, y: y, width: 1, height: 1)
    }

    // MARK: NSSharingServicePickerDelegate

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        if currentPicker === sharingServicePicker { currentPicker = nil }
    }
}
