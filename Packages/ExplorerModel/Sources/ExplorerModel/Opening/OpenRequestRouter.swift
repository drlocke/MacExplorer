import ExplorerCore
import Foundation

/// A request from outside MacExplorer (TAB-034): Terminal `open`, Spotlight, the Dock, other
/// apps through Launch Services, the `macexplorer://open` URL scheme, the Services menu, the
/// Dock menu and Apple Events.
public nonisolated enum OpenRequest: Hashable, Sendable {
    /// Folders to show (in request order).
    case folders([URL])
    /// Locations to show (Dock menu entries, URL-scheme searches).
    case locations([Location])
    /// Files to reveal: their folder opens and they are selected (open-documents events with
    /// files, MAC-G062, `file.showInMacExplorer`).
    case reveal([URL])
    /// A reopen event (`rapp`, a Dock click) without a folder.
    case reopen
}

/// Where a routed location went.
public nonisolated enum OpenRouteResult: Hashable, Sendable {
    /// An existing tab that already showed it was activated.
    case reusedTab(UUID)
    /// A new tab opened in an existing window.
    case newTab(UUID)
    /// A new window opened.
    case newWindow(UUID)
    /// The front window was activated (reopen with windows open).
    case activatedWindow(UUID)
}

/// Routes external open requests (TAB-034):
///
/// 1. With `general.reuseTabShowingFolder` (default on) a tab that already shows the folder
///    (same identity) is activated and its window comes to the front (un-minimized).
/// 2. Otherwise, with `general.openExternalFoldersInNewTab` (default on) a new tab opens in the
///    frontmost window on the active Space per `general.tabs.newTabPosition` and becomes active.
/// 3. Otherwise, or when no window is on the active Space, a new window opens.
///
/// Several folders of one request open as tabs of the same target window in request order.
/// Paths under `/System/Volumes/Data/…` are shown in their firmlinked form (NAV-008).
/// Revealed files open their folder with the files selected; a reopen event without a folder
/// opens a new window at the start location when no window is open.
public final class OpenRequestRouter {
    /// The frontmost browser window on the active Space (the app answers from
    /// `NSApp.orderedWindows`, excluding the spare window); `nil` when none is there.
    public var frontmostWindowOnActiveSpace: () -> WindowModel?

    private unowned let app: AppModel

    init(app: AppModel) {
        self.app = app
        frontmostWindowOnActiveSpace = { [unowned app] in app.keyWindow ?? app.windows.first }
    }

    /// Routes a request; returns where each location went.
    @discardableResult
    public func route(_ request: OpenRequest) async -> [OpenRouteResult] {
        switch request {
        case .folders(let urls):
            // Paths from other apps may use the Data volume's form (NAV-008).
            return await route(urls.map { (Location.folderLocation(app.userFacingURL($0)), [ItemID]()) })
        case .locations(let locations):
            return await route(locations.map { (app.userFacingLocation($0), [ItemID]()) })
        case .reveal(let urls):
            var byFolder: [(Location, [ItemID])] = []
            for url in urls.map(app.userFacingURL) {
                let folder = Location.folderLocation(url.deletingLastPathComponent())
                if let index = byFolder.firstIndex(where: { $0.0.isSameLocation(as: folder) }) {
                    byFolder[index].1.append(ItemID(url: url))
                } else {
                    byFolder.append((folder, [ItemID(url: url)]))
                }
            }
            return await route(byFolder)
        case .reopen:
            if let window = frontmostWindowOnActiveSpace() ?? app.windows.first {
                app.onWindowActivationRequested?(window)
                return [.activatedWindow(window.id)]
            }
            let window = await app.openWindow()
            app.onWindowActivationRequested?(window)
            return [.newWindow(window.id)]
        }
    }

    private func route(_ targets: [(Location, [ItemID])]) async -> [OpenRouteResult] {
        var results: [OpenRouteResult] = []
        var targetWindow: WindowModel?
        for (location, selecting) in targets {
            if app.settings[AppSettings.Keys.generalReuseTabShowingFolder], let tab = existingTab(showing: location), let window = tab.window {
                window.selectAndAnnounce(tab)
                window.focusSide(tab)
                if !selecting.isEmpty { tab.selection.expectSelection(of: selecting) }
                app.onWindowActivationRequested?(window)
                results.append(.reusedTab(tab.id))
                continue
            }
            if targetWindow == nil, app.settings[AppSettings.Keys.generalOpenExternalFoldersInNewTab] {
                targetWindow = frontmostWindowOnActiveSpace()
            }
            if let window = targetWindow {
                let tab = window.openTab(at: location, activate: true, selecting: selecting, origin: .external)
                app.onWindowActivationRequested?(window)
                results.append(.newTab(tab.id))
            } else {
                let window = await app.openWindow(at: location, selecting: selecting, origin: .external)
                app.onWindowActivationRequested?(window)
                targetWindow = window
                results.append(.newWindow(window.id))
            }
        }
        return results
    }

    /// A tab that already shows the location (compared by identity, not by `==`).
    public func existingTab(showing location: Location) -> TabModel? {
        let ordered = [app.keyWindow].compactMap { $0 } + app.windows.filter { $0.id != app.keyWindowID }
        for window in ordered {
            if let active = window.activeTab, active.location.isSameLocation(as: location) { return active }
            if let tab = window.allTabs.first(where: { $0.location.isSameLocation(as: location) }) { return tab }
        }
        return nil
    }
}
