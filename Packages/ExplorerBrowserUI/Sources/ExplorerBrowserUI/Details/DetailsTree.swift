import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The disclosure state of a Details row (VIEWS-G230).
enum DetailsDisclosure: Hashable, Sendable {
    /// The location shows no triangles (search results, This Mac, the setting off): no slot.
    case none
    /// The row cannot expand (files, packages, aliases, links); the slot stays empty so names
    /// line up with the folders of the same level.
    case leaf
    /// A collapsed folder row.
    case collapsed
    /// An expanded folder row.
    case expanded

    /// Whether the row shows a chevron.
    var showsChevron: Bool { self == .collapsed || self == .expanded }
}

/// The placeholder row of an expanded folder whose children are not shown (VIEWS-G233).
enum DetailsPlaceholder: Hashable, Sendable {
    /// "Loading…" with a small spinner.
    case loading
    /// One inline error row ("You don't have permission to see its contents.").
    case message(String)
}

/// One outline item of the Details view: an item row (at any level of the inline expansion), a
/// group header row (VIEW-051) or the placeholder row of an expanded folder. The outline
/// compares items by identity, so nodes are reused by key across rebuilds.
@MainActor
final class DetailsNode: NSObject {
    /// What the node stands for.
    enum Kind: Hashable {
        /// An item at a row of the snapshot, or a child row of an expanded folder.
        case item(ItemID)
        /// A group header.
        case group(String)
        /// The "Loading…" or error row of an expanded folder (VIEWS-G233).
        case placeholder(ItemID)
    }

    /// The reuse key (the group and item identities).
    let key: String
    /// The kind.
    let kind: Kind
    /// The snapshot row of a root item node (the row of the item in its group).
    fileprivate(set) var snapshotRow: Int = 0
    /// The group of a group node.
    fileprivate(set) var group: ContentsGroup?
    /// The members of a group node with the rows of their expanded descendants (filled while the
    /// rows are materialized, and by ``DetailsTree/roots``).
    fileprivate(set) var children: [DetailsNode] = []
    /// The group node of an item inside a group.
    fileprivate(set) weak var parentGroup: DetailsNode?
    /// The group of a member row (`nil` outside groups).
    fileprivate(set) var memberGroupID: String?
    /// The level of the inline expansion: 0 for the tab's own items (VIEWS-G230).
    fileprivate(set) var depth = 0
    /// The expanded folder row the node belongs to (`nil` at level 0).
    fileprivate(set) var inlineParent: ItemID?
    /// The item of a row that is not in the snapshot (children of expanded folders, dimmed
    /// parents kept by the filters).
    fileprivate(set) var inlineItem: FileItem?
    /// The disclosure state.
    fileprivate(set) var disclosure: DetailsDisclosure = .none
    /// A parent row kept only because its children match the filters (VIEWS-G234).
    fileprivate(set) var isDimmed = false
    /// The content of a placeholder node.
    fileprivate(set) var placeholder: DetailsPlaceholder?
    /// The tree generation the node was configured for (its row facts are valid only then).
    fileprivate var stamp = -1

    init(key: String, kind: Kind) {
        self.key = key
        self.kind = kind
    }

    /// The stand-in for a row the tree does not have: a placeholder without content, so it has
    /// no item, cannot be selected and draws nothing.
    static let vacant = DetailsNode(key: "vacant", kind: .placeholder(ItemID(rawValue: "")))

    /// The item identity of an item node.
    var itemID: ItemID? {
        if case .item(let id) = kind { return id }
        return nil
    }

    /// The group identity of a group node.
    var groupID: String? {
        if case .group(let id) = kind { return id }
        return nil
    }

    /// The keyboard stop of the node (`nil` for placeholders, which are skipped).
    var stop: ItemStop? {
        switch kind {
        case .item(let id): .item(id)
        case .group(let id): .groupHeader(id)
        case .placeholder: nil
        }
    }
}

/// What the tree needs of the tab's inline expansion (VIEWS-G230 … VIEWS-G234): the Model's
/// ``InlineExpansion`` behind an adapter, so the tree can be built without a tab in tests.
@MainActor
protocol DetailsInlineSource {
    /// Whether the location shows disclosure triangles at all (the slot is reserved).
    var showsTriangles: Bool { get }
    /// The expanded folder rows (any level).
    var expandedIDs: Set<ItemID> { get }
    /// Whether the column filters keep dimmed parents of matching children (VIEWS-G234): the
    /// root rows then come from ``filteredRootRows()``.
    var filtersRootRows: Bool { get }
    /// Whether an item of a kind can expand.
    func isExpandable(kind: ItemKind) -> Bool
    /// Whether a folder row is expanded.
    func isExpanded(_ id: ItemID) -> Bool
    /// The rows directly under an expanded folder row (items, the loading or the error row).
    func children(of id: ItemID) -> [InlineRow]
    /// The root rows when they differ from the snapshot: with column filters and expanded
    /// folders, parents that do not match stay (dimmed) while children match; `nil` = the
    /// snapshot's rows.
    func filteredRootRows() -> [InlineRow]?
}

/// The rows of the Details outline for one snapshot (VIEW-007, VIEW-051, VIEWS-G230).
///
/// The outline is flat for AppKit: every row is a root item. Group headers are group rows
/// without children (collapsing a group removes its members' rows), and the rows of expanded
/// folders follow their folder's row (the levels are drawn by the cells and reported to
/// VoiceOver by the row views). AppKit asks only for the rows it shows, so the tree keeps two
/// storages:
///
/// - **Derived** (no row below the root level): the rows are the snapshot's rows, with a header
///   row before each group's members (none for the members of a collapsed group). A node is
///   made when its row is first asked for and kept by key until the outline reloads, so
///   rebuilding the tree for a 100 000-item snapshot costs O(groups) and materializes no item
///   (VIEW-204, SRCH-020, VIEWS-G286).
/// - **Materialized** (expanded folders show their children, or the column filters keep dimmed
///   parents, VIEWS-G233, VIEWS-G234): every row has its node, built in one pass.
@MainActor
final class DetailsTree {
    /// The snapshot the tree was built from.
    private(set) var snapshot = ContentsSnapshot.empty
    /// The collapsed groups the rows were flattened with.
    private(set) var collapsedGroups: Set<String> = []
    /// Whether the rows show disclosure triangles (VIEWS-G230).
    private(set) var showsTriangles = false
    /// Whether rows below the root level are shown.
    private(set) var hasInlineRows = false
    /// Whether every row has a node built (inline rows or filtered root rows).
    private(set) var isMaterialized = false
    /// Changes whenever rows move (rebuild, collapse): nodes configured for another generation
    /// are configured again when their row is asked for.
    private(set) var generation = 0

    // Materialized rows.
    private var materializedRoots: [DetailsNode] = []
    private var materializedRows: [DetailsNode] = []
    private var materializedRowsByItem: [ItemID: [Int]] = [:]
    private var materializedRowByGroup: [String: Int] = [:]
    private var materializedRowByKey: [String: Int] = [:]

    /// One group of the derived rows: its header row and the number of member rows shown.
    private struct Segment {
        var headerRow: Int
        var memberCount: Int
    }
    private var segments: [Segment] = []
    private var groupIndexByID: [String: Int] = [:]
    private var derivedRowCount = 0

    private var source: (any DetailsInlineSource)?
    /// The nodes by key: every node handed out since the outline last reloaded (AppKit keeps the
    /// items it was given and compares them by identity).
    private var cache: [String: DetailsNode] = [:]
    /// The nodes of the derived rows asked for in this generation, by row.
    private var nodesByRow: [Int: DetailsNode] = [:]
    /// The snapshot rows of every identity when items appear in several groups (multi-valued
    /// group keys); built on first use.
    private var occurrences: [ItemID: [Int]]?

    /// The deepest level the tree builds (a guard against cycles in a misbehaving source).
    static let maximumDepth = 64

    /// Whether the rows are grouped.
    var isGrouped: Bool { !snapshot.groups.isEmpty }

    /// Whether the rows are the snapshot's rows one to one (not grouped, nothing below the
    /// root level): changes can be applied from the identities they name.
    var isDerivedFlat: Bool { !isMaterialized && !isGrouped }

    /// The number of rows the outline shows.
    var rowCount: Int {
        if isMaterialized { return materializedRows.count }
        return isGrouped ? derivedRowCount : snapshot.count
    }

    // MARK: Building

    /// Rebuilds the tree for a snapshot (nodes are reused by key).
    func rebuild(snapshot: ContentsSnapshot, collapsedGroups: Set<String>, inline: (any DetailsInlineSource)? = nil) {
        self.snapshot = snapshot
        showsTriangles = inline?.showsTriangles ?? false
        source = showsTriangles ? inline : nil
        occurrences = nil
        if let source, needsMaterializing(source, snapshot: snapshot) {
            isMaterialized = true
            buildMaterialized(source: source)
        } else {
            isMaterialized = false
            hasInlineRows = false
            materializedRoots = []
            materializedRows = []
            materializedRowsByItem = [:]
            materializedRowByGroup = [:]
            materializedRowByKey = [:]
        }
        flatten(collapsedGroups: collapsedGroups)
    }

    /// Whether rows below the root level (or filtered root rows) must be built.
    private func needsMaterializing(_ source: any DetailsInlineSource, snapshot: ContentsSnapshot) -> Bool {
        if source.filtersRootRows { return true }
        return source.expandedIDs.contains { snapshot.contains($0) }
    }

    /// Adopts a snapshot with the same order and groups (loaded values changed the items in
    /// place) without rebuilding the nodes; returns `false` when the structure differs.
    func replaceSnapshotKeepingStructure(_ newSnapshot: ContentsSnapshot) -> Bool {
        guard newSnapshot.count == snapshot.count, newSnapshot.order == snapshot.order, newSnapshot.groups == snapshot.groups else { return false }
        snapshot = newSnapshot
        return true
    }

    /// Recomputes the rows for a collapsed-group set.
    func flatten(collapsedGroups: Set<String>) {
        self.collapsedGroups = collapsedGroups
        generation += 1
        nodesByRow.removeAll(keepingCapacity: true)
        if isMaterialized {
            flattenMaterialized()
            return
        }
        segments.removeAll(keepingCapacity: true)
        groupIndexByID.removeAll(keepingCapacity: true)
        var row = 0
        for (index, group) in snapshot.groups.enumerated() {
            let members = collapsedGroups.contains(group.id) ? 0 : group.rows.count
            segments.append(Segment(headerRow: row, memberCount: members))
            groupIndexByID[group.id] = index
            row += 1 + members
        }
        derivedRowCount = row
    }

    /// The outline dropped every item it held (a full reload): the derived nodes are made again
    /// for the rows it asks for next.
    func outlineDidReload() {
        nodesByRow.removeAll(keepingCapacity: true)
        guard !isMaterialized else { return }
        cache = cache.filter { $0.value.groupID != nil }
    }

    /// Keeps only the nodes of the given rows (and the group headers). The outline may still
    /// hold a dropped node: it is matched to its row by key, and the row gets a new node when
    /// it is asked for.
    func trimNodes(keepingRows rows: Range<Int>) {
        guard !isMaterialized else { return }
        var kept: [String: DetailsNode] = [:]
        for (key, node) in cache where node.groupID != nil { kept[key] = node }
        for row in rows {
            if let node = node(at: row) { kept[node.key] = node }
        }
        cache = kept
    }

    /// Forgets the nodes of rows the outline removed (their keys).
    func forgetNodes(keys: some Sequence<String>) {
        guard !isMaterialized else { return }
        for key in keys { cache[key] = nil }
    }

    /// The keys of every row in order (O(rows): diffs of small lists).
    func rowKeys() -> [String] {
        if isMaterialized { return materializedRows.map(\.key) }
        guard isGrouped else { return (0..<snapshot.count).map { snapshot.id(atRow: $0).rawValue } }
        var keys: [String] = []
        keys.reserveCapacity(derivedRowCount)
        for (index, group) in snapshot.groups.enumerated() {
            let prefix = "group:" + group.id
            keys.append(prefix)
            guard segments[index].memberCount > 0 else { continue }
            for row in group.rows { keys.append(prefix + "|" + snapshot.id(atRow: row).rawValue) }
        }
        return keys
    }

    // MARK: Rows

    /// The node at a row.
    func node(at row: Int) -> DetailsNode? {
        guard row >= 0, row < rowCount else { return nil }
        if isMaterialized { return materializedRows[row] }
        if let node = nodesByRow[row] { return node }
        let node: DetailsNode
        if isGrouped {
            let index = segmentIndex(containingRow: row)
            let segment = segments[index]
            node = row == segment.headerRow
                ? headerNode(index)
                : itemNode(snapshotRow: snapshot.groups[index].rows.lowerBound + row - segment.headerRow - 1, group: index)
        } else {
            node = itemNode(snapshotRow: row, group: nil)
        }
        nodesByRow[row] = node
        return node
    }

    /// The item identity of a row without making its node (`nil` for headers and placeholders).
    func itemID(atRow row: Int) -> ItemID? {
        guard row >= 0, row < rowCount else { return nil }
        if isMaterialized { return materializedRows[row].itemID }
        if let node = nodesByRow[row] { return node.itemID }
        guard isGrouped else { return snapshot.id(atRow: row) }
        let index = segmentIndex(containingRow: row)
        let segment = segments[index]
        guard row != segment.headerRow else { return nil }
        return snapshot.id(atRow: snapshot.groups[index].rows.lowerBound + row - segment.headerRow - 1)
    }

    /// The row of a node, `nil` when the tree does not show it.
    func row(of node: DetailsNode) -> Int? {
        if isMaterialized {
            guard let row = materializedRowByKey[node.key], materializedRows[row] === node || materializedRows[row].key == node.key else { return nil }
            return row
        }
        switch node.kind {
        case .group(let groupID):
            return groupIndexByID[groupID].map { segments[$0].headerRow }
        case .placeholder:
            return nil
        case .item(let id):
            guard isGrouped else { return snapshot.row(of: id) }
            guard let groupID = node.memberGroupID, let index = groupIndexByID[groupID] else { return nil }
            let rows = snapshot.groups[index].rows
            return snapshotRows(of: id).first { rows.contains($0) }.flatMap { outlineRow(ofSnapshotRow: $0, group: index) }
        }
    }

    /// The node of a group header.
    func groupNode(_ groupID: String) -> DetailsNode? {
        if isMaterialized { return materializedRowByGroup[groupID].map { materializedRows[$0] } }
        return groupIndexByID[groupID].map { headerNode($0) }
    }

    /// The first row of an item, `nil` when it is not shown (collapsed group, filtered).
    func firstRow(of id: ItemID) -> Int? {
        if isMaterialized { return materializedRowsByItem[id]?.first }
        guard isGrouped else { return snapshot.row(of: id) }
        for row in snapshotRows(of: id) {
            if let outline = outlineRow(ofSnapshotRow: row) { return outline }
        }
        return nil
    }

    /// The row of a stop.
    func row(of stop: ItemStop) -> Int? {
        switch stop {
        case .item(let id): firstRow(of: id)
        case .groupHeader(let groupID): rowOfGroup(groupID)
        }
    }

    /// The row of a group header.
    func rowOfGroup(_ groupID: String) -> Int? {
        if isMaterialized { return materializedRowByGroup[groupID] }
        return groupIndexByID[groupID].map { segments[$0].headerRow }
    }

    /// The rows after a group's header: its members with the rows of their expanded
    /// descendants (empty while the group is collapsed).
    func memberRows(ofGroup groupID: String) -> Range<Int>? {
        if isMaterialized {
            guard let header = materializedRowByGroup[groupID] else { return nil }
            var end = header + 1
            while end < materializedRows.count, materializedRows[end].groupID == nil { end += 1 }
            return (header + 1)..<end
        }
        guard let index = groupIndexByID[groupID] else { return nil }
        let segment = segments[index]
        return (segment.headerRow + 1)..<(segment.headerRow + 1 + segment.memberCount)
    }

    /// The item of an item node.
    func item(of node: DetailsNode) -> FileItem? {
        guard let id = node.itemID else { return nil }
        if let inlineItem = node.inlineItem { return inlineItem }
        if node.stamp == generation, node.snapshotRow < snapshot.count { return snapshot[node.snapshotRow] }
        return snapshot.item(withID: id)
    }

    /// The item shown at any level (children of expanded folders included).
    func item(withID id: ItemID) -> FileItem? {
        if isMaterialized {
            guard let row = materializedRowsByItem[id]?.first else { return nil }
            return item(of: materializedRows[row])
        }
        guard firstRow(of: id) != nil else { return nil }
        return snapshot.item(withID: id)
    }

    /// The rows of the given items (every row of an item shown in several groups).
    func rows(of ids: some Sequence<ItemID>) -> IndexSet {
        var set = IndexSet()
        if isMaterialized {
            for id in ids { for row in materializedRowsByItem[id] ?? [] { set.insert(row) } }
            return set
        }
        for id in ids {
            if !isGrouped {
                if let row = snapshot.row(of: id) { set.insert(row) }
                continue
            }
            for row in snapshotRows(of: id) {
                if let outline = outlineRow(ofSnapshotRow: row) { set.insert(outline) }
            }
        }
        return set
    }

    /// The rows of an expanded folder's block: its own row and the rows of every descendant
    /// below it (the drop highlight of VIEWS-G236); one row for a collapsed folder.
    func blockRows(ofRow row: Int) -> ClosedRange<Int>? {
        guard row >= 0, row < rowCount else { return nil }
        guard isMaterialized else { return row...row }
        let rows = materializedRows
        let depth = rows[row].depth
        var last = row
        var next = row + 1
        while rows.indices.contains(next), rows[next].groupID == nil, rows[next].depth > depth {
            last = next
            next += 1
        }
        return row...last
    }

    /// The row of an item's expanded parent folder (`nil` at level 0).
    func parentRow(ofRow row: Int) -> Int? {
        guard isMaterialized, let node = node(at: row), let parent = node.inlineParent else { return nil }
        let rows = materializedRows
        // The parent precedes the row in the same block (it may appear in several groups).
        var index = row - 1
        while index >= 0 {
            if rows[index].itemID == parent { return index }
            if rows[index].groupID != nil { break }
            index -= 1
        }
        return firstRow(of: parent)
    }

    /// The nodes the tree holds: every row's while materialized, otherwise only those of the
    /// rows asked for since the outline last reloaded (tests: a large list builds no node per row).
    var nodeCount: Int { isMaterialized ? materializedRows.count : cache.count }

    /// The group rows by identity (tests; O(groups)).
    var rowByGroup: [String: Int] {
        if isMaterialized { return materializedRowByGroup }
        return Dictionary(uniqueKeysWithValues: groupIndexByID.map { ($0.key, segments[$0.value].headerRow) })
    }

    /// Every row's node in order (O(rows): tests and small lists).
    var rows: [DetailsNode] {
        if isMaterialized { return materializedRows }
        return (0..<rowCount).compactMap { node(at: $0) }
    }

    /// The root nodes: group headers with their members as ``DetailsNode/children`` (also the
    /// members of collapsed groups), else the rows (O(rows): tests and small lists).
    var roots: [DetailsNode] {
        if isMaterialized { return materializedRoots }
        guard isGrouped else { return rows }
        return snapshot.groups.indices.map { index in
            let header = headerNode(index)
            header.children = snapshot.groups[index].rows.map { itemNode(snapshotRow: $0, group: index) }
            return header
        }
    }

    // MARK: Navigation (VIEW-184, VIEW-051)

    /// The stop a keyboard move reaches: ↓ goes to the next item (skipping headers and
    /// placeholder rows), ↑ to the previous row (a group's first item goes up to its header),
    /// Home/End to the first/last item, PgUp/PgDn by `pageRows` rows.
    func stop(from current: ItemStop?, move: ItemMove, pageRows: Int) -> ItemStop? {
        let count = rowCount
        guard count > 0 else { return nil }
        let currentRow = current.flatMap { row(of: $0) }
        switch move {
        case .home:
            return firstItemRow(from: 0, forward: true).flatMap { stop(atRow: $0) }
        case .end:
            return firstItemRow(from: count - 1, forward: false).flatMap { stop(atRow: $0) }
        case .down:
            guard let currentRow else { return firstItemRow(from: 0, forward: true).flatMap { stop(atRow: $0) } }
            return firstItemRow(from: currentRow + 1, forward: true).flatMap { stop(atRow: $0) }
        case .up:
            guard let currentRow else { return firstItemRow(from: 0, forward: true).flatMap { stop(atRow: $0) } }
            var row = currentRow - 1
            while row >= 0 {
                if let stop = stop(atRow: row) { return stop }
                row -= 1
            }
            return nil
        case .pageDown:
            let start = min(count - 1, (currentRow ?? -1) + max(1, pageRows))
            return (firstItemRow(from: start, forward: true) ?? firstItemRow(from: count - 1, forward: false)).flatMap { stop(atRow: $0) }
        case .pageUp:
            let start = max(0, (currentRow ?? 0) - max(1, pageRows))
            return (firstItemRow(from: start, forward: false) ?? firstItemRow(from: 0, forward: true)).flatMap { stop(atRow: $0) }
        case .left, .right:
            return nil
        }
    }

    /// The keyboard stop of a row without making its node.
    private func stop(atRow row: Int) -> ItemStop? {
        guard row >= 0, row < rowCount else { return nil }
        if isMaterialized { return materializedRows[row].stop }
        guard isGrouped else { return .item(snapshot.id(atRow: row)) }
        let index = segmentIndex(containingRow: row)
        let segment = segments[index]
        if row == segment.headerRow { return .groupHeader(snapshot.groups[index].id) }
        return .item(snapshot.id(atRow: snapshot.groups[index].rows.lowerBound + row - segment.headerRow - 1))
    }

    /// Whether a row shows an item.
    private func isItemRow(_ row: Int) -> Bool {
        if isMaterialized { return materializedRows[row].itemID != nil }
        guard isGrouped else { return true }
        return segments[segmentIndex(containingRow: row)].headerRow != row
    }

    private func firstItemRow(from start: Int, forward: Bool) -> Int? {
        var row = start
        while row >= 0, row < rowCount {
            if isItemRow(row) { return row }
            row += forward ? 1 : -1
        }
        return nil
    }

    // MARK: Derived rows

    /// The group whose rows contain an outline row (binary search over the headers).
    private func segmentIndex(containingRow row: Int) -> Int {
        var low = 0
        var high = segments.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if segments[middle].headerRow <= row { low = middle } else { high = middle - 1 }
        }
        return low
    }

    /// The group that contains a snapshot row (binary search over the groups' rows).
    private func groupIndex(containingSnapshotRow row: Int) -> Int? {
        let groups = snapshot.groups
        var low = 0
        var high = groups.count - 1
        while low <= high {
            let middle = (low + high) / 2
            let rows = groups[middle].rows
            if row < rows.lowerBound { high = middle - 1 } else if row >= rows.upperBound { low = middle + 1 } else { return middle }
        }
        return nil
    }

    /// The outline row of a snapshot row, `nil` inside a collapsed group.
    private func outlineRow(ofSnapshotRow row: Int, group knownGroup: Int? = nil) -> Int? {
        guard let index = knownGroup ?? groupIndex(containingSnapshotRow: row) else { return nil }
        let segment = segments[index]
        guard segment.memberCount > 0 else { return nil }
        return segment.headerRow + 1 + row - snapshot.groups[index].rows.lowerBound
    }

    /// The snapshot rows of an identity (several with multi-valued group keys).
    private func snapshotRows(of id: ItemID) -> [Int] {
        if isGrouped, snapshot.counts.visible < snapshot.count {
            if occurrences == nil {
                var index: [ItemID: [Int]] = [:]
                for row in 0..<snapshot.count { index[snapshot.id(atRow: row), default: []].append(row) }
                occurrences = index
            }
            return occurrences?[id] ?? []
        }
        return snapshot.row(of: id).map { [$0] } ?? []
    }

    private func headerNode(_ index: Int) -> DetailsNode {
        let group = snapshot.groups[index]
        let key = "group:" + group.id
        let node = cache[key] ?? DetailsNode(key: key, kind: .group(group.id))
        cache[key] = node
        if node.stamp != generation {
            node.group = group
            node.children = []
            node.parentGroup = nil
            node.memberGroupID = nil
            node.depth = 0
            node.inlineParent = nil
            node.inlineItem = nil
            node.disclosure = .none
            node.isDimmed = false
            node.placeholder = nil
            node.stamp = generation
        }
        return node
    }

    private func itemNode(snapshotRow: Int, group index: Int?) -> DetailsNode {
        let id = snapshot.id(atRow: snapshotRow)
        let groupID = index.map { snapshot.groups[$0].id }
        let key = groupID.map { "group:" + $0 + "|" + id.rawValue } ?? id.rawValue
        let node = cache[key] ?? DetailsNode(key: key, kind: .item(id))
        cache[key] = node
        if node.stamp != generation || node.snapshotRow != snapshotRow {
            node.snapshotRow = snapshotRow
            node.memberGroupID = groupID
            node.parentGroup = index.map { headerNode($0) }
            node.children = []
            node.depth = 0
            node.inlineParent = nil
            node.inlineItem = nil
            node.isDimmed = false
            node.placeholder = nil
            node.disclosure = disclosure(ofSnapshotRow: snapshotRow, id: id)
            node.stamp = generation
        }
        return node
    }

    /// The disclosure of a root row from its kind alone (no item is materialized).
    private func disclosure(ofSnapshotRow row: Int, id: ItemID) -> DetailsDisclosure {
        guard let source else { return .none }
        let kind = snapshot.table.rows.kind(at: Int(snapshot.order[row]))
        guard source.isExpandable(kind: kind) else { return .leaf }
        return source.isExpanded(id) ? .expanded : .collapsed
    }

    // MARK: Materialized rows

    /// Builds every node: root items, or group headers with their members, each followed by the
    /// rows of its expanded descendants.
    private func buildMaterialized(source: any DetailsInlineSource) {
        hasInlineRows = false
        var reused: [String: DetailsNode] = [:]
        let generation = self.generation + 1
        func node(_ key: String, _ kind: DetailsNode.Kind) -> DetailsNode {
            let existing = cache[key] ?? DetailsNode(key: key, kind: kind)
            reused[key] = existing
            return existing
        }
        /// Configures an item node's level and disclosure.
        func configure(_ item: DetailsNode, fileItem: FileItem, depth: Int, parent: ItemID?, storesItem: Bool, isDimmed: Bool, groupID: String?) {
            item.depth = depth
            item.inlineParent = parent
            item.inlineItem = storesItem ? fileItem : nil
            item.isDimmed = isDimmed
            item.placeholder = nil
            item.memberGroupID = groupID
            item.children = []
            item.stamp = generation
            if source.isExpandable(kind: fileItem.kind) {
                item.disclosure = source.isExpanded(fileItem.id) ? .expanded : .collapsed
            } else {
                item.disclosure = .leaf
            }
        }
        /// Appends the rows of an expanded folder's descendants.
        func appendDescendants(of parentID: ItemID, depth: Int, prefix: String, parentGroup: DetailsNode?, into list: inout [DetailsNode]) {
            guard depth <= Self.maximumDepth else { return }
            for row in source.children(of: parentID) {
                hasInlineRows = true
                switch row.kind {
                case .item(let child):
                    let childNode = node(prefix + child.id.rawValue, .item(child.id))
                    configure(childNode, fileItem: child, depth: depth, parent: parentID, storesItem: true, isDimmed: row.isDimmed, groupID: parentGroup?.groupID)
                    childNode.parentGroup = parentGroup
                    list.append(childNode)
                    if childNode.disclosure == .expanded {
                        appendDescendants(of: child.id, depth: depth + 1, prefix: prefix, parentGroup: parentGroup, into: &list)
                    }
                case .loading, .message:
                    let placeholder = node(prefix + "placeholder:" + parentID.rawValue, .placeholder(parentID))
                    placeholder.depth = depth
                    placeholder.inlineParent = parentID
                    placeholder.inlineItem = nil
                    placeholder.disclosure = .none
                    placeholder.isDimmed = false
                    placeholder.parentGroup = parentGroup
                    placeholder.memberGroupID = parentGroup?.groupID
                    placeholder.children = []
                    placeholder.stamp = generation
                    if case .message(let text) = row.kind { placeholder.placeholder = .message(text) } else { placeholder.placeholder = .loading }
                    list.append(placeholder)
                }
            }
        }
        var roots: [DetailsNode] = []
        if snapshot.groups.isEmpty {
            roots.reserveCapacity(snapshot.count)
            if let filtered = source.filteredRootRows() {
                // Column filters with expanded folders: parents that do not match stay dimmed
                // while their children match (VIEWS-G234).
                for row in filtered {
                    guard let fileItem = row.item else { continue }
                    let item = node(fileItem.id.rawValue, .item(fileItem.id))
                    let snapshotRow = snapshot.row(of: fileItem.id)
                    item.snapshotRow = snapshotRow ?? 0
                    item.parentGroup = nil
                    configure(item, fileItem: fileItem, depth: 0, parent: nil, storesItem: snapshotRow == nil, isDimmed: row.isDimmed, groupID: nil)
                    roots.append(item)
                    if item.disclosure == .expanded { appendDescendants(of: fileItem.id, depth: 1, prefix: "", parentGroup: nil, into: &roots) }
                }
            } else {
                for row in 0..<snapshot.count {
                    let fileItem = snapshot[row]
                    let item = node(fileItem.id.rawValue, .item(fileItem.id))
                    item.snapshotRow = row
                    item.parentGroup = nil
                    configure(item, fileItem: fileItem, depth: 0, parent: nil, storesItem: false, isDimmed: false, groupID: nil)
                    roots.append(item)
                    if item.disclosure == .expanded { appendDescendants(of: fileItem.id, depth: 1, prefix: "", parentGroup: nil, into: &roots) }
                }
            }
        } else {
            for group in snapshot.groups {
                let header = node("group:" + group.id, .group(group.id))
                header.group = group
                header.parentGroup = nil
                header.memberGroupID = nil
                header.depth = 0
                header.inlineParent = nil
                header.inlineItem = nil
                header.disclosure = .none
                header.isDimmed = false
                header.placeholder = nil
                header.stamp = generation
                let prefix = "group:" + group.id + "|"
                var members: [DetailsNode] = []
                members.reserveCapacity(group.rows.count)
                for row in group.rows {
                    let fileItem = snapshot[row]
                    let member = node(prefix + fileItem.id.rawValue, .item(fileItem.id))
                    member.snapshotRow = row
                    member.parentGroup = header
                    configure(member, fileItem: fileItem, depth: 0, parent: nil, storesItem: false, isDimmed: false, groupID: group.id)
                    members.append(member)
                    // Group By applies to the root level only: children stay under their
                    // parent row inside the parent's group (VIEWS-G234).
                    if member.disclosure == .expanded { appendDescendants(of: fileItem.id, depth: 1, prefix: prefix, parentGroup: header, into: &members) }
                }
                header.children = members
                roots.append(header)
            }
        }
        materializedRoots = roots
        cache = reused
    }

    /// The materialized rows for the collapsed-group set.
    private func flattenMaterialized() {
        var rows: [DetailsNode] = []
        rows.reserveCapacity(snapshot.count + snapshot.groups.count)
        var rowsByItem: [ItemID: [Int]] = [:]
        var rowByGroup: [String: Int] = [:]
        var rowByKey: [String: Int] = [:]
        for root in materializedRoots {
            // Nodes keep their facts; the new generation is theirs as well.
            root.stamp = generation
            if let groupID = root.groupID {
                rowByGroup[groupID] = rows.count
                rowByKey[root.key] = rows.count
                rows.append(root)
                guard !collapsedGroups.contains(groupID) else { continue }
                for child in root.children {
                    child.stamp = generation
                    if let id = child.itemID { rowsByItem[id, default: []].append(rows.count) }
                    rowByKey[child.key] = rows.count
                    rows.append(child)
                }
            } else {
                if let id = root.itemID { rowsByItem[id, default: []].append(rows.count) }
                rowByKey[root.key] = rows.count
                rows.append(root)
            }
        }
        materializedRows = rows
        materializedRowsByItem = rowsByItem
        materializedRowByGroup = rowByGroup
        materializedRowByKey = rowByKey
    }
}

/// The tab's ``InlineExpansion`` as the tree's source (VIEWS-G230). The Model decides what can
/// expand (real folders of folders, the Trash and archives, with the setting on) and lists the
/// children; the availability is read once per build.
@MainActor
struct InlineExpansionSource: DetailsInlineSource {
    let expansion: InlineExpansion
    let showsTriangles: Bool
    let expandedIDs: Set<ItemID>
    private let isFiltered: Bool

    init(tab: TabModel) {
        expansion = tab.inlineExpansion
        showsTriangles = expansion.isAvailable
        expandedIDs = Set(tab.expandedFolders)
        isFiltered = tab.contents.settings.isFiltered && tab.contents.settings.groupBy == nil
    }

    var filtersRootRows: Bool { isFiltered && !expandedIDs.isEmpty }

    func isExpandable(kind: ItemKind) -> Bool {
        // The Model expands real folders and folders inside archives (with triangles shown).
        showsTriangles && (kind == .folder || kind == .archiveFolder)
    }

    func isExpanded(_ id: ItemID) -> Bool { expandedIDs.contains(id) }

    func children(of id: ItemID) -> [InlineRow] { expansion.children(of: id) }

    func filteredRootRows() -> [InlineRow]? {
        guard filtersRootRows else { return nil }
        return expansion.rows.filter { $0.depth == 0 }
    }
}
