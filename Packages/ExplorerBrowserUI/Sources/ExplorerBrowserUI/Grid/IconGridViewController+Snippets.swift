import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The snippet a visible Content row received (SRCH-024), for the file version it was made for.
struct ResolvedSnippet {
    /// The modification date of the file the snippet was extracted from.
    var modified: Date?
    /// The snippet, `nil` when the file has no content hit or an unsupported format.
    var snippet: ContentSnippet?
}

// MARK: - Snippets (VIEW-009, SRCH-024)

/// The match snippet line of Content search results: the search session extracts snippets off
/// the main actor for the visible rows only (scrolled-away rows cancel theirs) and caches them
/// per file version; a row redraws when its snippet arrives.
extension IconGridViewController {
    /// Whether the tab's search shows snippet lines: Content search results with highlighting
    /// on and a query whose terms match file contents.
    var searchShowsSnippets: Bool {
        guard let context, case .search = context.tab.location else { return false }
        let search = context.tab.search
        return search.highlightsMatches && search.highlighter?.hasSnippets == true
    }

    /// The query whose snippets are shown (`nil` outside searches).
    private var currentSnippetQuery: String? {
        guard let context, case .search(let request) = context.tab.location else { return nil }
        return request.query
    }

    /// The snippet of a row: the one it received, else the session's cache.
    func snippet(for item: FileItem) -> ContentSnippet? {
        guard let context, snippetQuery == currentSnippetQuery else { return nil }
        if let resolved = resolvedSnippets[item.id], resolved.modified == item.dateModified { return resolved.snippet }
        return context.tab.search.cachedSnippet(for: item)
    }

    /// Requests the snippets of the visible rows and cancels the others (after scrolling,
    /// reloads and content changes).
    func updateVisibleSnippets() {
        guard let context, presentation.showsSnippetLine else {
            cancelSnippets()
            return
        }
        let query = currentSnippetQuery
        if query != snippetQuery {
            cancelSnippets()
            resolvedSnippets.removeAll()
            snippetQuery = query
        }
        var visible: [ItemID: FileItem] = [:]
        for item in collectionView.visibleItems() {
            guard let indexPath = collectionView.indexPath(for: item),
                  let fileItem = self.item(at: GridPosition(section: indexPath.section, item: indexPath.item)) else { continue }
            visible[fileItem.id] = fileItem
        }
        let search = context.tab.search
        search.setVisibleSnippetItems(Set(visible.keys))
        for (id, task) in snippetTasks where visible[id] == nil {
            task.cancel()
            snippetTasks[id] = nil
        }
        for (id, item) in visible where snippetTasks[id] == nil {
            if let resolved = resolvedSnippets[id], resolved.modified == item.dateModified { continue }
            snippetTasks[id] = Task { [weak self] in
                let snippet = await search.snippet(for: item)
                guard !Task.isCancelled, let self, self.snippetQuery == query else { return }
                self.snippetTasks[id] = nil
                self.resolvedSnippets[id] = ResolvedSnippet(modified: item.dateModified, snippet: snippet)
                if snippet != nil { self.refreshItems([id]) }
            }
        }
    }

    /// Stops every snippet request of the layout.
    func cancelSnippets() {
        for task in snippetTasks.values { task.cancel() }
        snippetTasks.removeAll()
    }

    /// The number of snippet requests running (tests).
    var runningSnippetRequests: Int { snippetTasks.count }
}
