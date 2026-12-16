import ExplorerCore
import Foundation

/// Decides which found items appear in the results (SRCH-031, SRCH-010, SRCH-011, SRCH-067,
/// SRCH-018): hidden items only while hidden items are shown, package contents and system
/// folders only with *System Files*, Trash items only in Trash searches, direct children only
/// for *Current folder only*. Pure; used by every backend and by the model to re-filter shown
/// results when the hidden-items setting changes.
public struct ResultFilter: Sendable, Hashable {
    /// `view.showHiddenItems` (or the request's `includesHiddenItems`).
    public var showsHiddenItems: Bool
    /// *System Files*: package contents and system folders are searched.
    public var includesSystemFiles: Bool
    /// The search runs in the Trash; Trash items are excluded everywhere else.
    public var searchesTrash: Bool
    /// The user's home folder (`~/.Trash`, `~/Library`).
    public var homeDirectory: URL
    /// The roots of the search. Hidden and package components are judged below the root that
    /// contains an item, so a search started inside a hidden folder or an opened package still
    /// finds its items.
    public var roots: [URL]
    /// Only direct children of the roots (SRCH-011).
    public var directChildrenOnly: Bool
    /// The absolute system folders skipped while *System Files* is off (SRCH-067).
    public var systemFolders: [String]

    /// Creates a filter; the defaults show no hidden items and include system files.
    public init(
        showsHiddenItems: Bool = false, includesSystemFiles: Bool = true, searchesTrash: Bool = false,
        homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true), roots: [URL] = [],
        directChildrenOnly: Bool = false, systemFolders: [String] = []
    ) {
        self.showsHiddenItems = showsHiddenItems
        self.includesSystemFiles = includesSystemFiles
        self.searchesTrash = searchesTrash
        self.homeDirectory = homeDirectory
        self.roots = roots
        self.directChildrenOnly = directChildrenOnly
        self.systemFolders = systemFolders
    }

    /// Whether an item is hidden by its flag (`UF_HIDDEN`, `kMDItemFSInvisible`) or its dot name.
    public static func isHidden(_ item: FileItem) -> Bool {
        item.isHiddenByFlagOrName || (item.archivePath?.split(separator: "/").contains { $0.hasPrefix(".") } ?? false)
    }

    /// Whether the item appears in the results.
    public func accepts(_ item: FileItem) -> Bool {
        let path = SearchPaths.canonicalPath(item.url.path(percentEncoded: false))
        let root = containingRoot(of: path)
        if directChildrenOnly, item.archivePath == nil {
            let parent = (path as NSString).deletingLastPathComponent
            guard roots.contains(where: { SearchPaths.canonicalPath($0.path(percentEncoded: false)) == parent }) else { return false }
        }
        let relative = root.map { relativeComponents(of: path, below: $0) } ?? SearchPaths.components(path)
        if !showsHiddenItems {
            if Self.isHidden(item) { return false }
            if relative.dropLast().contains(where: { $0.hasPrefix(".") }) { return false }
        }
        if !searchesTrash, SearchPaths.isInTrash(path, homeDirectory: homeDirectory),
           !(root.map { SearchPaths.isInTrash($0, homeDirectory: homeDirectory) } ?? false) {
            return false
        }
        if !includesSystemFiles {
            if relative.dropLast().contains(where: SearchPaths.isPackageName) { return false }
            for folder in systemFolders where SearchPaths.isPath(path, inside: folder) && path != folder {
                // A search started inside a system folder keeps its own subtree.
                if let root, SearchPaths.isPath(root, inside: folder) { continue }
                return false
            }
        }
        return true
    }

    /// Filters a result list.
    public func filter(_ items: [FileItem]) -> [FileItem] {
        items.filter(accepts)
    }

    func containingRoot(of path: String) -> String? {
        roots.map { SearchPaths.canonicalPath($0.path(percentEncoded: false)) }
            .filter { SearchPaths.isPath(path, inside: $0) }
            .max { $0.count < $1.count }
    }

    func relativeComponents(of path: String, below root: String) -> [Substring] {
        let rootComponents = SearchPaths.components(root).count
        return Array(SearchPaths.components(path).dropFirst(rootComponents))
    }
}
