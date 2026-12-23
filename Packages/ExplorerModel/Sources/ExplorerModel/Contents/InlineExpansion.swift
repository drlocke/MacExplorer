import ExplorerCore
import Foundation
import Observation

/// One row of Details with inline expansion (VIEWS-G230): an item at a level, or the
/// "Loading…" / error row of an expanded folder.
public nonisolated struct InlineRow: Hashable, Sendable, Identifiable {
    /// What the row shows.
    public enum Kind: Hashable, Sendable {
        /// An item.
        case item(FileItem)
        /// "Loading…" / „Wird geladen …“ with a small spinner (after 150 ms, VIEWS-G233).
        case loading
        /// One inline error row ("You don’t have permission to see its contents.").
        case message(String)
    }

    /// The row's content.
    public var kind: Kind
    /// The level: 0 for the tab's own items, 1 for their children …
    public var depth: Int
    /// The expanded folder row the row belongs to (`nil` at level 0).
    public var parentID: ItemID?
    /// Whether the row shows a disclosure triangle.
    public var isExpandable: Bool
    /// Whether the folder is expanded.
    public var isExpanded: Bool
    /// A parent kept only because children match the column filters: drawn in
    /// `secondaryLabelColor` (VIEWS-G234).
    public var isDimmed: Bool

    /// A row.
    public init(kind: Kind, depth: Int, parentID: ItemID?, isExpandable: Bool = false, isExpanded: Bool = false, isDimmed: Bool = false) {
        self.kind = kind
        self.depth = depth
        self.parentID = parentID
        self.isExpandable = isExpandable
        self.isExpanded = isExpanded
        self.isDimmed = isDimmed
    }

    /// The item of an item row.
    public var item: FileItem? {
        if case .item(let item) = kind { return item }
        return nil
    }

    /// A stable identity: the item's, or the parent's for its placeholder rows.
    public var id: String {
        switch kind {
        case .item(let item): item.id.rawValue
        case .loading: "loading:" + (parentID?.rawValue ?? "")
        case .message: "message:" + (parentID?.rawValue ?? "")
        }
    }
}

/// The items of other levels that a selection may contain (Details inline expansion,
/// VIEWS-G235). ``SelectionModel`` consults it for ranges, Select All, type-ahead and the
/// selected items, so one selection spans every level.
@MainActor
public protocol SelectionRowSource: AnyObject {
    /// The visible item rows in display order across levels (collapsed groups left out).
    var displayedItemIDs: [ItemID] { get }
    /// Every selectable item across levels (the items of collapsed groups included).
    var selectableItemIDs: Set<ItemID> { get }
    /// Whether the source shows rows below the root level. Without them its rows are the
    /// contents' own, and the selection answers from the contents without building the rows
    /// (GATE-R1: a 100 000-item folder in Details).
    var hasExpandedRows: Bool { get }
    /// An item of any level shown by the source (children of expanded folders).
    func item(withID id: ItemID) -> FileItem?
    /// Whether an item is shown at a level of the source now.
    func isSelectable(_ id: ItemID) -> Bool
}

/// The inline expansion of folder rows in Details (VIEWS-G230 … VIEWS-G235): expanded folders
/// list their children lazily through a ``DirectoryTree`` (every item, not only folders), each
/// level is sorted and filtered with the tab's arrangement (group-by applies to the root level
/// only), and the flattened ``rows`` interleave the tab's own items with the children of
/// expanded folders.
///
/// The expansion state is ``TabModel/expandedFolders`` (it travels with the history's view
/// state); ``expand(_:)``, ``collapse(_:)`` and the recursive variants write it. Only real
/// folders expand — never packages, aliases or symbolic links — and only in locations that are
/// folders, the Trash or archives (search results, tag views, This Mac, Network, Home and Gallery
/// stay flat). Children update live through the tree's folder watching.
@Observable
public final class InlineExpansion: SelectionRowSource {
    /// Increments whenever ``rows`` changed (children loaded, expansion, arrangement).
    public private(set) var revision = 0
    /// The status text of the last recursive expansion that hit its limit (VIEWS-G232).
    public private(set) var limitMessage: String?

    @ObservationIgnored private unowned let tab: TabModel
    @ObservationIgnored private var storageTree: DirectoryTree?
    @ObservationIgnored private var treeToken: ObserverToken?
    @ObservationIgnored private var contentsToken: ObserverToken?
    /// Children of expanded folders by identity, with their tree key and parent.
    @ObservationIgnored private var childItems: [ItemID: FileItem] = [:]
    @ObservationIgnored private var keys: [ItemID: DirectoryTreeKey] = [:]
    @ObservationIgnored private var idsByKey: [DirectoryTreeKey: ItemID] = [:]
    @ObservationIgnored private var parents: [ItemID: ItemID] = [:]
    @ObservationIgnored private var levelCache: [DirectoryTreeKey: [(item: FileItem, isDimmed: Bool)]] = [:]
    @ObservationIgnored private var rowsCache: [InlineRow]?
    @ObservationIgnored private var rowIDsCache: Set<ItemID>?
    @ObservationIgnored private var recursiveTask: Task<DirectoryTreeExpansion?, Never>?

    /// Whether the rows last reported (``revision``) included rows below the root level.
    @ObservationIgnored private var reportedRowsBelowRoot = false

    init(tab: TabModel) {
        self.tab = tab
        contentsToken = tab.contents.addObserver { [weak self] change in
            self?.contentsDidChange(change)
        }
    }

    /// A contents change re-arranges every level while folder rows are expanded. Without
    /// expanded rows the rows are the contents' own: the contents change itself updates the
    /// views and the selection, so ``revision`` stays and no listener rebuilds its rows a second
    /// time for every batch of a large folder or a streaming search (SRCH-020, GATE-R1).
    private func contentsDidChange(_ change: ContentsChange) {
        if change.cause == .location {
            resetForLocation()
        } else if hasExpandedRows || reportedRowsBelowRoot {
            invalidate()
        } else {
            dropRowCaches()
        }
    }

    // MARK: Availability

    /// Whether the tab's location shows disclosure triangles in Details (`view.details.
    /// disclosureTriangles` on; real folders, the Trash, archives).
    public var isAvailable: Bool {
        guard tab.app.settings[AppSettings.Keys.viewDetailsDisclosureTriangles] else { return false }
        switch tab.location {
        case .folder, .trash, .archive, .special: return true
        default: return false
        }
    }

    /// Whether an item row shows a disclosure triangle: folders (also unreadable ones, which
    /// expand to their error row) and folders inside archives; never packages, aliases or
    /// symbolic links.
    public func isExpandable(_ item: FileItem) -> Bool {
        guard isAvailable else { return false }
        return item.kind == .folder || item.kind == .archiveFolder
    }

    /// Whether a folder row is expanded.
    public func isExpanded(_ id: ItemID) -> Bool {
        isAvailable && tab.expandedFolders.contains(id)
    }

    // MARK: Expanding (VIEWS-G231, VIEWS-G232)

    /// → : expands folder rows (at any level); rows that cannot expand are ignored.
    public func expand(_ ids: [ItemID]) {
        var expanded = tab.expandedFolders
        for id in ids where !expanded.contains(id) {
            guard let item = item(withID: id), isExpandable(item) else { continue }
            expanded.append(id)
        }
        guard expanded != tab.expandedFolders else { return }
        // The tab mirrors the change into the tree at once (`syncExpandedFolders`).
        isExpandingByUser = true
        tab.expandedFolders = expanded
        isExpandingByUser = false
    }

    /// ← : collapses folder rows; their descendants keep their expansion (expanding again shows
    /// them as they were).
    public func collapse(_ ids: [ItemID]) {
        let collapsing = Set(ids)
        let remaining = tab.expandedFolders.filter { !collapsing.contains($0) }
        if remaining != tab.expandedFolders { tab.expandedFolders = remaining }
    }

    /// ⌥← : collapses folder rows and forgets the expansion of all their descendants.
    public func collapseRecursively(_ ids: [ItemID]) {
        let roots = Set(ids)
        let remaining = tab.expandedFolders.filter { id in
            if roots.contains(id) { return false }
            var parent = parents[id]
            while let current = parent {
                if roots.contains(current) { return false }
                parent = parents[current]
            }
            return true
        }
        if remaining != tab.expandedFolders { tab.expandedFolders = remaining }
    }

    /// ⌥→, ⌥-click on a triangle: expands folder rows and their descendants breadth-first, at
    /// most 10 000 new rows and 16 levels (2 on network volumes), never into packages, links or
    /// other volumes. ⎋, ⌘. and navigating away cancel it (``cancelRecursiveExpansion()``).
    /// Returns the combined result, `nil` when nothing could expand.
    @discardableResult
    public func expandRecursively(_ ids: [ItemID], rowLimit: Int = 10_000, depthLimit: Int = 16) async -> DirectoryTreeExpansion? {
        cancelRecursiveExpansion()
        let starts = ids.compactMap { id -> (ItemID, DirectoryTreeKey, Bool)? in
            guard let item = item(withID: id), isExpandable(item), let key = key(for: item) else { return nil }
            return (id, key, usesNetworkPolicy(item.url))
        }
        guard !starts.isEmpty else { return nil }
        let tree = self.tree
        let task = Task { [weak self] () -> DirectoryTreeExpansion? in
            var total = DirectoryTreeExpansion(expanded: [], rowCount: 0, reachedLimit: false, wasCancelled: false)
            for (_, key, isNetwork) in starts {
                let remaining = rowLimit - total.rowCount
                guard remaining > 0 else { break }
                let result = await tree.expandRecursively(from: key, rowLimit: remaining, depthLimit: isNetwork ? min(depthLimit, 2) : depthLimit)
                total.expanded += result.expanded
                total.rowCount += result.rowCount
                total.reachedLimit = total.reachedLimit || result.reachedLimit
                total.wasCancelled = total.wasCancelled || result.wasCancelled
                if result.reachedLimit || result.wasCancelled { break }
            }
            self?.adoptTreeExpansion(roots: starts.map(\.0), keys: total.expanded)
            return total
        }
        recursiveTask = task
        let result = await task.value
        if recursiveTask == task { recursiveTask = nil }
        limitMessage = result?.limitMessage
        return result
    }

    /// Stops a running recursive expansion (⎋, ⌘., navigation).
    public func cancelRecursiveExpansion() {
        recursiveTask?.cancel()
        recursiveTask = nil
    }

    // MARK: Rows

    /// The flattened rows in display order: every root row of the contents (collapsed groups
    /// left out) followed by the rows of its expanded descendants. With column or kind filters
    /// (and no grouping) an expanded folder that does not match stays, dimmed, while any of its
    /// descendants matches (VIEWS-G234).
    public var rows: [InlineRow] {
        if let rowsCache { return rowsCache }
        var result: [InlineRow] = []
        let contents = tab.contents
        let snapshot = contents.snapshot
        let settings = contents.settings
        if settings.isFiltered, settings.groupBy == nil, !tab.expandedFolders.isEmpty, let table = tab.directory?.table {
            var unfiltered = settings
            unfiltered.columnFilters = []
            unfiltered.kindFilter = []
            let all = ContentsArranger.arrange(table, settings: unfiltered, context: contents.contextProvider(), generation: 0)
            let matching = snapshot.visibleIDs
            for item in all.items {
                if matching.contains(item.id) {
                    appendRow(item, depth: 0, parentID: nil, isDimmed: false, into: &result)
                } else if isExpandable(item), tab.expandedFolders.contains(item.id), let key = key(for: item),
                          !arrangedChildren(of: key, parentID: item.id).isEmpty {
                    appendRow(item, depth: 0, parentID: nil, isDimmed: true, into: &result)
                }
            }
        } else {
            for row in contents.displayedRows {
                appendRow(snapshot[row], depth: 0, parentID: nil, isDimmed: false, into: &result)
            }
        }
        rowsCache = result
        return result
    }

    /// The rows directly under an expanded folder row (the outline view's data source); `[]`
    /// for rows that are not expanded.
    public func children(of id: ItemID) -> [InlineRow] {
        guard isExpanded(id), let item = item(withID: id), let key = key(for: item) else { return [] }
        let depth = depth(of: id) + 1
        switch tree.state(of: key) {
        case .notLoaded, .loading(showsPlaceholder: false):
            return tree.isLoaded(key) ? childRows(of: key, parentID: id, depth: depth) : []
        case .loading(showsPlaceholder: true):
            return tree.isLoaded(key) ? childRows(of: key, parentID: id, depth: depth) : [InlineRow(kind: .loading, depth: depth, parentID: id)]
        case .loaded:
            return childRows(of: key, parentID: id, depth: depth)
        case .accessDenied:
            return [InlineRow(kind: .message(DirectoryTree.accessDeniedText), depth: depth, parentID: id)]
        case .failed:
            return [InlineRow(kind: .message(DirectoryTree.unavailableText), depth: depth, parentID: id)]
        case .cloudOnly:
            return [InlineRow(kind: .message(ExplorerError(.notDownloaded).message), depth: depth, parentID: id)]
        }
    }

    /// The level of a row (0 for the tab's own items).
    public func depth(of id: ItemID) -> Int {
        var depth = 0
        var current = parents[id]
        while let parent = current {
            depth += 1
            current = parents[parent]
        }
        return depth
    }

    /// The expanded folder row an item belongs to (`nil` at level 0): ← on a child row whose
    /// folder is not expanded selects this row (VIEWS-G231).
    public func parent(of id: ItemID) -> ItemID? { parents[id] }

    /// The folder a paste, New Folder or drop onto a row goes into: the row itself for an
    /// expanded folder row, else the tab's folder (VIEWS-G235).
    public func destinationFolder(forRow id: ItemID?) -> URL? {
        guard let id, isExpanded(id), let item = item(withID: id), item.kind == .folder else { return tab.folderURL }
        return item.url
    }

    // MARK: SelectionRowSource

    public var displayedItemIDs: [ItemID] { rows.compactMap(\.item?.id) }

    public var selectableItemIDs: Set<ItemID> {
        var ids = tab.contents.snapshot.visibleIDs
        for row in rows { if let id = row.item?.id { ids.insert(id) } }
        return ids
    }

    /// Whether the tab shows rows below the root level (a selection may span levels).
    public var hasExpandedRows: Bool { isAvailable && !tab.expandedFolders.isEmpty }

    public func item(withID id: ItemID) -> FileItem? {
        tab.contents.item(withID: id) ?? childItems[id] ?? tab.contents.anyItem(withID: id)
    }

    public func isSelectable(_ id: ItemID) -> Bool {
        if let rowIDsCache { return rowIDsCache.contains(id) }
        let ids = Set(rows.compactMap(\.item?.id))
        rowIDsCache = ids
        return ids.contains(id)
    }

    /// Releases the cached children of collapsed rows (critical memory pressure, VIEWS-G284).
    func releaseCollapsedNodes() {
        storageTree?.releaseCollapsedNodes()
    }

    /// Expanded network folders are polled only while the tab is in the foreground (TABS-G12).
    func setPollingAllowed(_ allowed: Bool) {
        isPollingAllowed = allowed
        storageTree?.setPollingAllowed(allowed)
    }

    // MARK: Internals

    @ObservationIgnored private var isPollingAllowed = true
    /// Whether the running change of the tab's expanded folders is the user expanding rows: only
    /// that loads the listing of a folder that is only in the cloud, a restored expansion never
    /// does (DEV-067).
    @ObservationIgnored private var isExpandingByUser = false

    private var tree: DirectoryTree {
        if let storageTree { return storageTree }
        let app = tab.app
        let usesPolling: (URL) -> Bool = { [weak app] url in app?.volumes.volume(containing: url)?.volumeClass.usesNetworkPolicy ?? false }
        let tree = DirectoryTree(lister: app.services.lister, watcher: app.services.watcher, subfolders: nil, archives: app.archiveTrees,
                                 scheduler: app.scheduler, options: treeOptions, usesPolling: usesPolling)
        treeToken = tree.addObserver { [weak self] change in self?.treeDidChange(change) }
        tree.setPollingAllowed(isPollingAllowed)
        storageTree = tree
        return tree
    }

    private var treeOptions: DirectoryTreeOptions {
        let arrangement = tab.contents.settings
        return DirectoryTreeOptions(foldersOnly: false, includesArchives: false, showsHiddenItems: arrangement.showsHiddenItems,
                                    hidesProtectedSystemFiles: arrangement.hidesProtectedSystemFiles,
                                    hidesArchiveMacMetadata: tab.app.settings[AppSettings.Keys.filesArchivesHideMacMetadata])
    }

    private func usesNetworkPolicy(_ url: URL) -> Bool {
        tab.app.volumes.volume(containing: url)?.volumeClass.usesNetworkPolicy ?? false
    }

    /// The tree key of a folder row (registered, so tree changes find the row again).
    private func key(for item: FileItem) -> DirectoryTreeKey? {
        if let known = keys[item.id] { return known }
        let key: DirectoryTreeKey
        switch item.kind {
        case .folder:
            key = .folder(item.url)
        case .archiveFolder:
            guard case .archive(let archive, let inner) = tab.location else { return nil }
            let childInner = item.archivePath ?? (inner.isEmpty ? item.name : inner + "/" + item.name)
            key = .archive(archive.modelPath, inner: childInner)
        default:
            return nil
        }
        keys[item.id] = key
        idsByKey[key] = item.id
        return key
    }

    /// Registers the loaded children of a node (identity, key and parent row).
    private func registerChildren(of key: DirectoryTreeKey) {
        let parentID = idsByKey[key]
        for entry in tree.children(of: key) {
            childItems[entry.item.id] = entry.item
            keys[entry.item.id] = entry.key
            idsByKey[entry.key] = entry.item.id
            if let parentID { parents[entry.item.id] = parentID }
        }
    }

    private func appendRow(_ item: FileItem, depth: Int, parentID: ItemID?, isDimmed: Bool, into rows: inout [InlineRow]) {
        let expandable = isExpandable(item)
        let expanded = expandable && tab.expandedFolders.contains(item.id)
        rows.append(InlineRow(kind: .item(item), depth: depth, parentID: parentID, isExpandable: expandable, isExpanded: expanded, isDimmed: isDimmed))
        guard expanded else { return }
        for child in children(of: item.id) {
            if let childItem = child.item {
                appendRow(childItem, depth: child.depth, parentID: item.id, isDimmed: child.isDimmed, into: &rows)
            } else {
                rows.append(child)
            }
        }
    }

    /// The sorted and filtered children of a loaded node.
    private func childRows(of key: DirectoryTreeKey, parentID: ItemID, depth: Int) -> [InlineRow] {
        arrangedChildren(of: key, parentID: parentID).map { entry in
            let expandable = isExpandable(entry.item)
            return InlineRow(kind: .item(entry.item), depth: depth, parentID: parentID, isExpandable: expandable,
                             isExpanded: expandable && tab.expandedFolders.contains(entry.item.id), isDimmed: entry.isDimmed)
        }
    }

    /// One level sorted with the tab's sort (no grouping below the root) and filtered with its
    /// column and kind filters; folders that do not match stay (dimmed) while expanded
    /// descendants match (VIEWS-G234).
    private func arrangedChildren(of key: DirectoryTreeKey, parentID: ItemID) -> [(item: FileItem, isDimmed: Bool)] {
        if let cached = levelCache[key] { return cached }
        let entries = tree.children(of: key)
        registerChildren(of: key)
        for entry in entries { parents[entry.item.id] = parentID }
        let table = ItemTable(entries.map(\.item))
        var settings = tab.contents.settings
        settings.groupBy = nil
        settings.groupBucketKind = nil
        settings.refinement = nil
        let context = tab.contents.contextProvider()
        let filtered = ContentsArranger.arrange(table, settings: settings, context: context, generation: 0)
        var result: [(item: FileItem, isDimmed: Bool)]
        if settings.isFiltered {
            let matching = filtered.visibleIDs
            var unfilteredSettings = settings
            unfilteredSettings.columnFilters = []
            unfilteredSettings.kindFilter = []
            let all = ContentsArranger.arrange(table, settings: unfilteredSettings, context: context, generation: 0).items
            result = all.compactMap { item in
                if matching.contains(item.id) { return (item, false) }
                guard isExpandable(item), tab.expandedFolders.contains(item.id), let childKey = keys[item.id] else { return nil }
                return arrangedChildren(of: childKey, parentID: item.id).isEmpty ? nil : (item, true)
            }
        } else {
            result = filtered.items.map { ($0, false) }
        }
        levelCache[key] = result
        return result
    }

    /// Mirrors ``TabModel/expandedFolders`` into the tree (the tab calls it when they change).
    func syncExpandedFolders() {
        guard isAvailable else {
            invalidate()
            return
        }
        let expanded = Set(tab.expandedFolders)
        if !expanded.isEmpty || storageTree != nil {
            let tree = self.tree
            for id in expanded {
                guard let item = item(withID: id), let key = key(for: item), !tree.isExpanded(key) else { continue }
                tree.expand(key, loadsCloudOnly: isExpandingByUser)
            }
            for (id, key) in keys where !expanded.contains(id) && tree.isExpanded(key) {
                tree.collapse(key)
            }
        }
        invalidate()
    }

    /// Records the folders a recursive expansion opened in the tab's expansion state.
    private func adoptTreeExpansion(roots: [ItemID], keys expandedKeys: [DirectoryTreeKey]) {
        for key in expandedKeys { registerChildren(of: key) }
        var expanded = tab.expandedFolders
        for id in roots where !expanded.contains(id) { expanded.append(id) }
        for key in expandedKeys {
            guard let id = idsByKey[key], !expanded.contains(id) else { continue }
            expanded.append(id)
        }
        if expanded != tab.expandedFolders { tab.expandedFolders = expanded } else { invalidate() }
    }

    private func treeDidChange(_ change: DirectoryTreeChange) {
        switch change {
        case .children(let key, let renamed):
            // The level as it was shown: children may have gone (moved to the Trash), and the
            // selection then applies the next-item rule among the folder's rows (OPS-075); a
            // rename only prunes (the rename itself selects the new name).
            let previousLevel = renamed.isEmpty ? levelCache[key] : nil
            let parentID = idsByKey[key]
            levelCache[key] = nil
            registerChildren(of: key)
            // A restored expansion of children whose folder just loaded (the history's view state
            // names grandchildren before their parents are listed).
            let expanded = Set(tab.expandedFolders)
            for entry in tree.children(of: key) where expanded.contains(entry.item.id) && !tree.isExpanded(entry.key) {
                tree.expand(entry.key)
            }
            invalidate(previousOrder: previousLevel.map { level in { (parentID.map { [$0] } ?? []) + level.map(\.item.id) } })
        case .state:
            invalidate()
        case .probes:
            break
        }
    }

    /// The arrangement or the root items changed: every level is arranged again.
    /// `previousOrder` gives the rows displayed before a change that removed child rows.
    private func invalidate(previousOrder: (() -> [ItemID])? = nil) {
        dropRowCaches()
        reportedRowsBelowRoot = hasExpandedRows
        revision += 1
        tab.selection.rowsDidChange(previousOrder: previousOrder)
    }

    /// Forgets the arranged levels and rows; they are built again when read.
    private func dropRowCaches() {
        if !levelCache.isEmpty { levelCache.removeAll() }
        rowsCache = nil
        rowIDsCache = nil
    }

    private func resetForLocation() {
        cancelRecursiveExpansion()
        storageTree?.tearDown()
        storageTree = nil
        treeToken?.cancel()
        treeToken = nil
        childItems.removeAll()
        keys.removeAll()
        idsByKey.removeAll()
        parents.removeAll()
        limitMessage = nil
        syncExpandedFolders()
    }

    /// Releases the tree (the tab closed).
    func tearDown() {
        cancelRecursiveExpansion()
        storageTree?.tearDown()
        storageTree = nil
        treeToken?.cancel()
        contentsToken?.cancel()
    }
}
