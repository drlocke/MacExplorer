import ExplorerCore
import Foundation

/// A search-results-style tab of given items ("Show in MacExplorer" of the File Operations
/// summary, OPS-G034): a search in the items' deepest common folder whose query names exactly
/// their paths, seeded with the items so the page shows them at once. The engine confirms the
/// list (items deleted meanwhile drop out); the page has the Folder column and every search
/// command, and Close Search returns to where the tab came from.
public nonisolated enum ItemListSearch {
    /// The AQS query that matches exactly `urls`: `path:="…"` restrictions joined by `OR`
    /// (a literal `"` in a path is written `""`).
    public static func query(for urls: [URL]) -> String {
        var seen = Set<String>()
        let clauses = urls.compactMap { url -> String? in
            let path = url.modelPath
            guard seen.insert(path).inserted else { return nil }
            return "path:=\"" + path.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return clauses.joined(separator: " OR ")
    }

    /// The deepest folder that contains every URL (the parent of a single item; `/` for items
    /// on different volumes).
    public static func commonFolder(of urls: [URL]) -> URL {
        let parents = urls.map { $0.deletingLastPathComponent().modelPath.split(separator: "/", omittingEmptySubsequences: true) }
        guard var common = parents.first else { return URL(filePath: "/", directoryHint: .isDirectory) }
        for components in parents.dropFirst() {
            var length = 0
            while length < min(common.count, components.count), common[length] == components[length] { length += 1 }
            common = Array(common.prefix(length))
        }
        return URL(filePath: "/" + common.joined(separator: "/"), directoryHint: .isDirectory)
    }

    /// The search request of an item list: every subfolder of the common folder, hidden and
    /// system items included (failed items can be both).
    public static func request(for urls: [URL]) -> SearchRequest {
        let options = SearchOptions(includesSubfolders: true, includesSystemFiles: true, includesHiddenItems: true)
        return SearchRequest(query: query(for: urls), scope: .folderLocation(commonFolder(of: urls)), options: options)
    }
}

extension AppModel {
    /// Show in MacExplorer (OPS-G034): opens a new active tab in `window` (default: the key
    /// window, else a new window) that lists the items of `urls` that still exist as search
    /// results. Returns the tab, `nil` when none of the items exists any more.
    @discardableResult
    public func showItems(_ urls: [URL], in window: WindowModel? = nil) async -> TabModel? {
        let fileSystem = services.fileSystem
        var items: [FileItem] = []
        var seen = Set<String>()
        for url in urls where seen.insert(url.modelPath).inserted {
            if let item = try? await fileSystem.item(at: url) { items.append(item) }
        }
        guard !items.isEmpty else { return nil }
        let request = ItemListSearch.request(for: items.map(\.url))
        searchProvider.seed(items, for: request)
        let tab: TabModel?
        let target: WindowModel
        if let window = window ?? keyWindow ?? windows.first {
            target = window
            tab = target.openTab(at: .search(request), activate: true)
        } else {
            target = await openWindow(at: .search(request))
            tab = target.activeTab
        }
        // The search field shows the query like any search tab.
        tab?.search.restore(request: request)
        onWindowActivationRequested?(target)
        return tab
    }
}
