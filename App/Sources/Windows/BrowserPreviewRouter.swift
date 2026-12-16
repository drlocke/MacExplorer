import AppKit
import ExplorerBrowserUI
import ExplorerModel
import ExplorerPreview
import Foundation

/// Quick Look of one browser window (MAC-G008): the `BrowserViewController` of the window's
/// active tab hosts the system panel. The window controller (the window's
/// ``ExplorerModel/PreviewControlling``) forwards Quick Look here through
/// `ChromeDependencies.quickLook` and reloads its own preview pane.
final class BrowserPreviewRouter: PreviewControlling {
    private weak var window: WindowModel?
    private let cache: BrowserViewCache

    /// A router for a window.
    init(window: WindowModel, cache: BrowserViewCache) {
        self.window = window
        self.cache = cache
    }

    /// The browser view of the active tab, when its views exist.
    var activeBrowser: BrowserViewController? {
        guard let tab = window?.activeTab else { return nil }
        return cache.cachedController(for: tab.id)
    }

    func toggleQuickLook(_ snapshot: QuickLookSnapshot) {
        _ = activeBrowser?.toggleQuickLook(snapshot)
    }

    func openQuickLook(_ snapshot: QuickLookSnapshot, fullScreen: Bool) {
        _ = activeBrowser?.openQuickLook(snapshot, fullScreen: fullScreen)
    }

    func closeQuickLook() {
        activeBrowser?.closeQuickLook()
    }

    var isQuickLookVisible: Bool { activeBrowser?.isQuickLookVisible ?? false }

    func quickLookSelectionDidChange(_ snapshot: QuickLookSnapshot) {
        activeBrowser?.quickLookSelectionDidChange(snapshot)
    }

    /// The preview pane belongs to the window controller, which reloads it itself.
    func refreshPreviewPane() {}
}
