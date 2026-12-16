import ExplorerCore
import Foundation

/// A tab prepared for session restore (TAB-070).
public struct RestoredTab: Hashable, Sendable {
    /// How the tab starts.
    public enum State: Hashable, Sendable {
        /// The location exists (a moved folder was followed through its bookmark).
        case ready
        /// The folder no longer exists: the tab opens at its nearest existing ancestor.
        case fellBackToAncestor(original: URL)
        /// The folder is on a network or unmounted volume: the tab shows its cached title with
        /// "Not connected" and [Connect]; nothing is mounted until the user activates it.
        case notConnected(volumeName: String?, remountURL: URL?)
    }

    /// The tab (its current entry updated for a followed move or an ancestor fallback).
    public var tab: TabState
    public var state: State
}

/// A window prepared for session restore: tabs that cannot be resolved are dropped.
public struct RestoredWindow: Hashable, Sendable {
    /// The window with the restorable tabs (the active tab falls back to the first one).
    public var window: WindowState
    /// The tabs in strip order with their start state.
    public var tabs: [RestoredTab]
}

/// Resolves the tabs of a stored session without UI and without mounting (TAB-070): moved
/// folders follow their bookmarks, deleted folders fall back to the nearest existing ancestor,
/// tabs on unmounted volumes are kept as "Not connected", unresolvable tabs are dropped and
/// windows left without tabs are dropped. Performs file-system I/O; call off the main actor
/// (``SessionStore/resolveForRestore(_:)`` does).
public enum SessionRestoreResolver {
    /// The restorable windows in the given order.
    public static func resolve(_ windows: [WindowState], bookmarks: any BookmarkResolving, homeDirectory: URL) -> [RestoredWindow] {
        windows.compactMap { window -> RestoredWindow? in
            let tabs = window.tabs.compactMap { resolve($0, bookmarks: bookmarks, homeDirectory: homeDirectory) }
            guard !tabs.isEmpty else { return nil }
            var restored = window
            restored.tabs = tabs.map(\.tab)
            if !restored.tabs.contains(where: { $0.id == window.selectedTabID }) { restored.selectedTabID = restored.tabs.first?.id }
            return RestoredWindow(window: restored, tabs: tabs)
        }
    }

    /// One tab, or `nil` when it cannot be restored at all.
    public static func resolve(_ tab: TabState, bookmarks: any BookmarkResolving, homeDirectory: URL) -> RestoredTab? {
        switch tab.location {
        case .folder(let url):
            guard url.isFileURL, !url.path.isEmpty else { return nil }
            let stored = StoredBookmark(data: tab.bookmark ?? Data(), path: url.standardizedFileURL.path)
            let resolution = bookmarks.resolve(stored, homeDirectory: homeDirectory)
            switch resolution.status {
            case .available where resolution.isDirectory != false:
                var copy = tab
                if resolution.url.standardizedFileURL.path != url.standardizedFileURL.path || resolution.updatedBookmark != nil {
                    copy.history.replaceCurrent(
                        .folder(resolution.url),
                        bookmark: resolution.updatedBookmark?.data ?? tab.bookmark,
                        cachedTitle: tab.history.current.cachedTitle
                    )
                }
                return RestoredTab(tab: copy, state: .ready)
            case .volumeUnavailable:
                return RestoredTab(tab: tab, state: .notConnected(volumeName: resolution.volumeName, remountURL: resolution.remountURL))
            case .available, .missing:
                return fallBack(tab, from: url, bookmarks: bookmarks)
            }
        case .archive(let archiveURL, _):
            guard SystemBookmarkResolver.exists(archiveURL) else { return fallBack(tab, from: archiveURL, bookmarks: bookmarks) }
            return RestoredTab(tab: tab, state: .ready)
        default:
            return RestoredTab(tab: tab, state: .ready)
        }
    }

    /// The nearest existing ancestor folder of `url` (the volume root at worst), `nil` when
    /// none exists.
    public static func nearestExistingAncestor(of url: URL) -> URL? {
        var current = url.standardizedFileURL
        while current.path != "/" {
            let parent = current.deletingLastPathComponent().standardizedFileURL
            guard parent.path != current.path else { return nil }
            if SystemBookmarkResolver.isDirectory(parent) { return parent }
            current = parent
        }
        return nil
    }

    private static func fallBack(_ tab: TabState, from url: URL, bookmarks: any BookmarkResolving) -> RestoredTab? {
        guard let ancestor = nearestExistingAncestor(of: url) else { return nil }
        var copy = tab
        let bookmark = bookmarks.bookmark(for: ancestor)
        copy.history.replaceCurrent(
            .folder(ancestor),
            bookmark: bookmark.hasBookmarkData ? bookmark.data : nil,
            viewState: .empty,
            cachedTitle: FileNameCodec.displayName(of: ancestor)
        )
        copy.cachedTitle = FileNameCodec.displayName(of: ancestor)
        return RestoredTab(tab: copy, state: .fellBackToAncestor(original: url))
    }
}

extension SessionStore {
    /// Resolves windows for restore off the caller's thread (see ``SessionRestoreResolver``).
    public func resolveForRestore(_ windows: [WindowState]) async -> [RestoredWindow] {
        let environment = restoreEnvironment
        return await BlockingWorker(label: "de.macexplorer.stores.session.restore").run {
            SessionRestoreResolver.resolve(windows, bookmarks: environment.bookmarks, homeDirectory: environment.homeDirectory)
        }
    }
}
