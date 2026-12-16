import ExplorerCore
import ExplorerFileSystem
import Foundation

/// A predicate that filters items (search refinements, SRCH-107, SEARCH-G010). Two predicates
/// with the same `id` are considered equal, so the arrangement is recomputed only when the
/// predicate really changes.
public nonisolated struct ItemPredicate: Sendable, Hashable {
    /// The identity of the predicate (for example the refined query text).
    public var id: String
    /// Returns whether an item stays visible.
    public var matches: @Sendable (FileItem) -> Bool

    /// A predicate.
    public init(id: String, matches: @escaping @Sendable (FileItem) -> Bool) {
        self.id = id
        self.matches = matches
    }

    public static func == (lhs: ItemPredicate, rhs: ItemPredicate) -> Bool { lhs.id == rhs.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Everything that decides which items a tab shows and in which order (VIEW-040 … VIEW-065,
/// VIEW-085). Layout-independent: every layout shows the same order (VIEW-045).
public nonisolated struct ArrangementSettings: Hashable, Sendable {
    /// The sort keys, primary first (`ViewSettings.sort`).
    public var sort: [ExplorerCore.SortDescriptor]
    /// The group key (`ViewSettings.groupBy`); `nil` = not grouped.
    public var groupBy: PropertyKey?
    /// The group order (`nil` = the property's default direction).
    public var groupAscending: Bool?
    /// The bucket kind of the grouping when it is not the group key's own (`ViewSettings.
    /// groupBucketKind`: Arrange By ▸ Month or Day of a Pictures library, DEV-110).
    public var groupBucketKind: BucketKind?
    /// `view.keepFoldersOnTop` (D-01).
    public var keepsFoldersOnTop: Bool
    /// `view.naturalSort`.
    public var usesNaturalOrder: Bool
    /// `view.showHiddenItems` (VIEW-085).
    public var showsHiddenItems: Bool
    /// `view.hideProtectedSystemFiles` (VIEW-110).
    public var hidesProtectedSystemFiles: Bool
    /// `view.showFileNameExtensions` (names sort and type-ahead as displayed).
    public var showsFileNameExtensions: Bool
    /// `view.sizeUnits` (size group labels).
    public var sizeUnits: SizeFormatter.Units
    /// The column filters of the tab's history entry (VIEW-060, VIEW-065).
    public var columnFilters: [ColumnFilterSelection]
    /// The Filter ▾ kind filter of the command bar (D-14); empty = not filtered.
    public var kindFilter: Set<KindMap.Kind>
    /// Ties break by path (items of several folders).
    public var breaksTiesByPath: Bool
    /// The search refinement filter.
    public var refinement: ItemPredicate?
    /// Keep the provider's order of each section while the sort is the default Name
    /// ascending (This Mac, DEV-001: Desktop … Movies, the startup volume first); any other sort
    /// applies as chosen. Every consumer of the snapshot (layouts, status bar, Quick Look,
    /// commands) then sees the same order.
    public var keepsProviderOrder = false
    /// Temps of running and journaled operations (OPS-G011): never listed, even with hidden
    /// items shown; `nil` = no operation engine.
    public var operationTemporaries: ItemPredicate?
    /// Folder and package sizes are measured into the directory model's side table (VIEW-029):
    /// sorting, grouping and filtering by Size read them (pending sizes act as missing values).
    public var readsFolderSizes = false

    /// Settings; the defaults sort by name with folders on top and hide hidden items.
    public init(
        sort: [ExplorerCore.SortDescriptor] = [ExplorerCore.SortDescriptor(key: .name)],
        groupBy: PropertyKey? = nil,
        groupAscending: Bool? = nil,
        keepsFoldersOnTop: Bool = true,
        usesNaturalOrder: Bool = true,
        showsHiddenItems: Bool = false,
        hidesProtectedSystemFiles: Bool = true,
        showsFileNameExtensions: Bool = true,
        sizeUnits: SizeFormatter.Units = .binary,
        columnFilters: [ColumnFilterSelection] = [],
        kindFilter: Set<KindMap.Kind> = [],
        breaksTiesByPath: Bool = false,
        refinement: ItemPredicate? = nil
    ) {
        self.sort = sort
        self.groupBy = groupBy
        self.groupAscending = groupAscending
        self.keepsFoldersOnTop = keepsFoldersOnTop
        self.usesNaturalOrder = usesNaturalOrder
        self.showsHiddenItems = showsHiddenItems
        self.hidesProtectedSystemFiles = hidesProtectedSystemFiles
        self.showsFileNameExtensions = showsFileNameExtensions
        self.sizeUnits = sizeUnits
        self.columnFilters = columnFilters
        self.kindFilter = kindFilter
        self.breaksTiesByPath = breaksTiesByPath
        self.refinement = refinement
    }

    /// The column filters that are active.
    public var activeColumnFilters: [ColumnFilterSelection] { columnFilters.filter(\.isActive) }

    /// Whether two settings show the same items of a table, only in another order, grouping or
    /// with other labels: the hidden-item rules, filters and refinement are the same (with an
    /// active column filter, also everything a filter value depends on).
    public static func showSameItems(_ lhs: ArrangementSettings, _ rhs: ArrangementSettings) -> Bool {
        guard lhs.showsHiddenItems == rhs.showsHiddenItems, lhs.hidesProtectedSystemFiles == rhs.hidesProtectedSystemFiles,
              lhs.activeColumnFilters == rhs.activeColumnFilters, lhs.kindFilter == rhs.kindFilter, lhs.refinement == rhs.refinement,
              lhs.operationTemporaries == rhs.operationTemporaries else { return false }
        guard !lhs.activeColumnFilters.isEmpty || !lhs.kindFilter.isEmpty else { return true }
        return lhs.showsFileNameExtensions == rhs.showsFileNameExtensions && lhs.readsFolderSizes == rhs.readsFolderSizes
            && lhs.sizeUnits == rhs.sizeUnits && lhs.usesNaturalOrder == rhs.usesNaturalOrder
    }

    /// Whether any column filter, the kind filter or a refinement is active (the status bar's
    /// "(filtered)", the command bar's Filter highlight).
    public var isFiltered: Bool { !activeColumnFilters.isEmpty || !kindFilter.isEmpty }

    /// Whether the provider's section order applies now (``keepsProviderOrder`` and the sort
    /// is Name ascending).
    public var appliesProviderOrder: Bool {
        keepsProviderOrder && sort.count == 1 && sort[0].key == .name && sort[0].ascending
    }

    /// Whether the sort or grouping reads an extended (T2/T3) property.
    public var readsExtendedProperties: Set<PropertyKey> {
        var keys = Set(sort.map(\.key))
        if let groupBy { keys.insert(groupBy) }
        for filter in activeColumnFilters { keys.insert(filter.key) }
        return keys.filter { key in
            guard let tier = PropertyCatalog.descriptor(for: key)?.tier else { return false }
            return tier != .t0 && tier != .t1
        }
    }

    /// Whether the sort, grouping or a filter uses Size while measured folder sizes exist
    /// (``readsFolderSizes``): the arrangement reads them from the side table, and a newly
    /// measured size re-arranges (``FolderContents/folderSizesChanged()``).
    public var readsSizeValues: Bool {
        readsFolderSizes && (sort.contains { $0.key == .size } || groupBy == .size || activeColumnFilters.contains { $0.key == .size })
    }
}

/// One group of a snapshot (VIEW-050 … VIEW-056).
public nonisolated struct ContentsGroup: Hashable, Sendable, Identifiable {
    /// The bucket identifier (collapsed state is stored by it, VIEW-052).
    public var id: String
    /// The bucket label ("Today", "Large (1 – 16 MB)").
    public var label: String
    /// "Label (count)".
    public var title: String
    /// The rows of the group in ``ContentsSnapshot/order``.
    public var rows: Range<Int>
    /// The bucket is Unspecified (always last).
    public var isUnspecified: Bool

    /// A group (tests and pages that build snapshots of their own).
    public init(id: String, label: String, title: String, rows: Range<Int>, isUnspecified: Bool) {
        self.id = id
        self.label = label
        self.title = title
        self.rows = rows
        self.isUnspecified = isUnspecified
    }

    /// The number of items.
    public var count: Int { rows.count }
}

/// The counts of the status bar (PANE-102, VIEW-065).
public nonisolated struct ContentCounts: Hashable, Sendable {
    /// The visible items after every filter.
    public var visible: Int
    /// The items after the hidden-items rule only (before column, kind and search filters).
    public var unfiltered: Int
    /// Items hidden by the hidden-items rule.
    public var hidden: Int
    /// Whether filters are active.
    public var isFiltered: Bool

    /// Counts.
    public init(visible: Int = 0, unfiltered: Int = 0, hidden: Int = 0, isFiltered: Bool = false) {
        self.visible = visible
        self.unfiltered = unfiltered
        self.hidden = hidden
        self.isFiltered = isFiltered
    }

    /// "N items" / "N items (filtered)" (PANE-102).
    public var itemsText: String {
        isFiltered ? loc("status.items.filtered \(visible)") : loc("status.items \(visible)")
    }
}

/// The ordered, filtered and grouped items one tab shows: a projection of 4-byte indices into
/// the shared ``ItemTable`` (VIEWS-G281). Every layout reads the same snapshot (VIEW-045).
public nonisolated struct ContentsSnapshot: Sendable {
    /// The table the indices refer to.
    public let table: ItemTable
    /// The visible items in display order (indices into ``table``). With a multi-valued group
    /// key an item appears once per group.
    public let order: [Int32]
    /// The groups (empty when not grouped).
    public let groups: [ContentsGroup]
    /// The counts.
    public let counts: ContentCounts
    /// The generation the snapshot was computed for.
    public let generation: Int
    private let firstRowByTableIndex: [Int32]

    /// An empty snapshot.
    public static let empty = ContentsSnapshot(table: .empty, order: [], groups: [], counts: ContentCounts(), generation: 0)

    /// A snapshot.
    public init(table: ItemTable, order: [Int32], groups: [ContentsGroup], counts: ContentCounts, generation: Int) {
        self.table = table
        self.order = order
        self.groups = groups
        self.counts = counts
        self.generation = generation
        var rows = [Int32](repeating: -1, count: table.count)
        for (row, index) in order.enumerated() where rows[Int(index)] < 0 {
            rows[Int(index)] = Int32(row)
        }
        firstRowByTableIndex = rows
    }

    /// A snapshot that reuses a row index computed for the same order over a table of the same
    /// shape (``replacingTable(_:)``: O(1) instead of O(n) per metadata batch, PANE-066).
    private init(table: ItemTable, order: [Int32], groups: [ContentsGroup], counts: ContentCounts, generation: Int, firstRowByTableIndex: [Int32]) {
        self.table = table
        self.order = order
        self.groups = groups
        self.counts = counts
        self.generation = generation
        self.firstRowByTableIndex = firstRowByTableIndex
    }

    /// The number of rows.
    public var count: Int { order.count }
    /// Whether nothing is visible.
    public var isEmpty: Bool { order.isEmpty }

    /// The item of a row.
    public subscript(row: Int) -> FileItem { table[Int(order[row])] }

    /// The items in display order.
    public var items: [FileItem] { order.map { table[Int($0)] } }

    /// The identity of a row (without materializing the item).
    public func id(atRow row: Int) -> ItemID { table.id(at: Int(order[row])) }

    /// The identities in display order (duplicates of multi-valued groups included).
    public var itemIDs: [ItemID] { order.map { table.id(at: Int($0)) } }

    /// The distinct visible identities (Select All, VIEW-188).
    public var visibleIDs: Set<ItemID> {
        let rows = table.rows
        var ids = Set<ItemID>(minimumCapacity: order.count)
        for index in order { ids.insert(rows.id(at: Int(index))) }
        return ids
    }

    /// The first row of an item, `nil` when it is not visible.
    public func row(of id: ItemID) -> Int? {
        guard let index = table.index(of: id) else { return nil }
        let row = firstRowByTableIndex[index]
        return row < 0 ? nil : Int(row)
    }

    /// Whether an item is visible.
    public func contains(_ id: ItemID) -> Bool { row(of: id) != nil }

    /// A visible item by identity.
    public func item(withID id: ItemID) -> FileItem? {
        guard contains(id) else { return nil }
        return table.item(withID: id)
    }

    /// The same arrangement over a table whose items changed in place (loaded details); `nil`
    /// when the table's shape differs (then the snapshot must be recomputed).
    public func replacingTable(_ newTable: ItemTable) -> ContentsSnapshot? {
        guard newTable.count == table.count else { return nil }
        // Same count and order over items changed in place: the same row of every table index.
        return ContentsSnapshot(table: newTable, order: order, groups: groups, counts: counts, generation: generation,
                                firstRowByTableIndex: firstRowByTableIndex)
    }

    /// The group that contains a row.
    public func group(containingRow row: Int) -> ContentsGroup? {
        groups.first { $0.rows.contains(row) }
    }
}

/// Computes snapshots (pure; runs off the main actor for large folders, §4.4).
public nonisolated enum ContentsArranger {
    /// The time and locale facts of an arrangement.
    public struct Context: Sendable {
        /// The moment relative date groups are computed for.
        public var now: Date
        /// The calendar.
        public var calendar: Calendar
        /// The collation locale.
        public var locale: Locale
        /// Home folder for computed values.
        public var homeDirectory: URL
        /// Loaded extended values (sorting and grouping by T2/T3 properties).
        public var valueProvider: (@Sendable (FileItem, PropertyKey) -> PropertyValue?)?
        /// The registry spelling of tags (group labels).
        public var tagSpelling: (@Sendable (String) -> String?)?

        /// A context.
        public init(now: Date = Date(), calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent,
                    homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
                    valueProvider: (@Sendable (FileItem, PropertyKey) -> PropertyValue?)? = nil,
                    tagSpelling: (@Sendable (String) -> String?)? = nil) {
            self.now = now
            self.calendar = calendar
            self.locale = locale
            self.homeDirectory = homeDirectory
            self.valueProvider = valueProvider
            self.tagSpelling = tagSpelling
        }
    }

    /// Filters, sorts and groups a table.
    public static func arrange(_ table: ItemTable, settings: ArrangementSettings, context: Context, generation: Int) -> ContentsSnapshot {
        let nameFormatter = DisplayNameFormatter(showsExtensions: settings.showsFileNameExtensions)
        let valueContext = PropertyValueContext(homeDirectory: context.homeDirectory)
        // 1. Hidden items (VIEW-085, VIEW-110): filtered at snapshot time, never re-enumerated.
        // Every row is materialized once (the table stores items column by column, VIEWS-G280).
        let rows = materializedRows(of: table)
        var shown: [Int32] = []
        shown.reserveCapacity(rows.count)
        let temporaries = settings.showsHiddenItems ? settings.operationTemporaries : nil
        for (index, item) in rows.enumerated() {
            // A temp of a running operation is never listed (it is hidden anyway while hidden
            // items are hidden); only names of the temp shape are checked.
            if let temporaries, item.name.hasPrefix(".mx-"), temporaries.matches(item) { continue }
            if ProtectedItems.isVisible(item, showHiddenItems: settings.showsHiddenItems, hideProtectedSystemFiles: settings.hidesProtectedSystemFiles) {
                shown.append(Int32(index))
            }
        }
        let hidden = rows.count - shown.count
        // Usually nothing is hidden: the rows themselves are the shown items (copying 100,000
        // items retains and releases every name and URL again, VIEWS-G286).
        var shownItems = hidden == 0 ? rows : shown.map { rows[Int($0)] }
        let unfiltered = shown.count
        // 2. Column filters, kind filter and search refinement (VIEW-060, D-14, SRCH-107).
        let groupContext = ItemGrouper.Context(
            now: context.now, calendar: context.calendar, locale: context.locale, sizeUnits: settings.sizeUnits,
            usesNaturalOrder: settings.usesNaturalOrder, nameFormatter: nameFormatter, valueContext: valueContext,
            valueProvider: context.valueProvider, tagSpelling: context.tagSpelling
        )
        let filters = settings.activeColumnFilters
        if !filters.isEmpty || !settings.kindFilter.isEmpty || settings.refinement != nil {
            let columnFilter = ColumnFilter(context: groupContext)
            let kindSelection = settings.kindFilter.isEmpty ? nil : ColumnFilter.kindSelection(settings.kindFilter)
            var kept: [Int32] = []
            var keptItems: [FileItem] = []
            for (index, item) in zip(shown, shownItems) {
                if !filters.isEmpty, !columnFilter.matches(item, selections: filters) { continue }
                if let kindSelection, !columnFilter.matches(item, selection: kindSelection) { continue }
                if let refinement = settings.refinement, !refinement.matches(item) { continue }
                kept.append(index)
                keptItems.append(item)
            }
            shown = kept
            shownItems = keptItems
        }
        // 3. Sort and group (VIEW-040 … VIEW-056).
        let visibleItems = shownItems
        let sorter = ItemSorter(options: ItemSorter.Options(
            sort: settings.sort.isEmpty ? [ExplorerCore.SortDescriptor(key: .name)] : settings.sort,
            keepsFoldersOnTop: settings.keepsFoldersOnTop, usesNaturalOrder: settings.usesNaturalOrder, locale: context.locale,
            breaksTiesByPath: settings.breaksTiesByPath, nameFormatter: nameFormatter, valueContext: valueContext,
            valueProvider: context.valueProvider
        ))
        var order: [Int32] = []
        var groups: [ContentsGroup] = []
        if let groupKey = settings.groupBy {
            let grouper = ItemGrouper(key: groupKey, ascending: settings.groupAscending, bucketKind: settings.groupBucketKind, context: groupContext)
            for group in grouper.groups(for: visibleItems, sortedBy: sorter) {
                let start = order.count
                order.append(contentsOf: group.itemIndices.map { shown[$0] })
                groups.append(ContentsGroup(id: group.bucket.id, label: group.bucket.label, title: group.title(locale: context.locale),
                                            rows: start..<order.count, isUnspecified: group.bucket.isUnspecified))
            }
        } else {
            order = sorter.sortedIndices(of: visibleItems).map { shown[$0] }
        }
        // An item can be in several groups (grouped by tags or authors): it is counted once.
        let visible = groups.isEmpty ? order.count : Set(order).count
        let counts = ContentCounts(visible: visible, unfiltered: unfiltered, hidden: hidden, isFiltered: settings.isFiltered)
        return ContentsSnapshot(table: table, order: order, groups: groups, counts: counts, generation: generation)
    }
}

nonisolated extension ContentsArranger {
    /// The rows above which a table is materialized on several threads.
    static let parallelMaterializationThreshold = 20_000

    /// Every row of a table as a ``FileItem``, in table order. Building a row creates its URL and
    /// strings, the largest single cost of arranging a big folder: large tables are built in
    /// chunks on all cores (VIEWS-G222: 100,000 items in their final order within 1 s).
    static func materializedRows(of table: ItemTable) -> [FileItem] {
        let rows = table.rows
        let count = rows.count
        guard count > parallelMaterializationThreshold else { return Array(rows) }
        let chunkSize = 4_096
        let chunks = (count + chunkSize - 1) / chunkSize
        return [FileItem](unsafeUninitializedCapacity: count) { buffer, initializedCount in
            let destination = UncheckedItemBuffer(base: buffer.baseAddress)
            DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                guard let base = destination.base else { return }
                let start = chunk * chunkSize
                for row in start..<min(count, start + chunkSize) {
                    (base + row).initialize(to: rows[row])
                }
            }
            initializedCount = count
        }
    }
}

/// The destination of the parallel materialization; every chunk writes only its own rows.
private nonisolated struct UncheckedItemBuffer: @unchecked Sendable {
    // @unchecked: the chunks write disjoint ranges, and the buffer outlives `concurrentPerform`.
    let base: UnsafeMutablePointer<FileItem>?
}

public extension ContentsSnapshot {
    /// The snapshot with the rows of every group (or of the whole list) in the order of the
    /// sections' item identities (the provider's order, ``ArrangementSettings/keepsProviderOrder``);
    /// items the sections do not list keep their relative order after the listed ones.
    nonisolated func inProviderOrder(of sections: [LocationSection]) -> ContentsSnapshot {
        var rank: [ItemID: Int] = [:]
        for id in sections.flatMap(\.itemIDs) where rank[id] == nil { rank[id] = rank.count }
        guard !rank.isEmpty, count > 1 else { return self }
        let ranges = groups.isEmpty ? [0..<count] : groups.map(\.rows)
        var reordered = order
        for range in ranges where range.count > 1 {
            let ranks = range.map { rank[id(atRow: $0)] ?? Int.max }
            let sorted = Array(range).enumerated().sorted { lhs, rhs in
                let a = ranks[lhs.offset], b = ranks[rhs.offset]
                return a != b ? a < b : lhs.offset < rhs.offset
            }
            for (position, entry) in sorted.enumerated() { reordered[range.lowerBound + position] = order[entry.element] }
        }
        guard reordered != order else { return self }
        return ContentsSnapshot(table: table, order: reordered, groups: groups, counts: counts, generation: generation)
    }
}
