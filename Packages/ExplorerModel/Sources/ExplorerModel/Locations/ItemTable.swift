import ExplorerCore
import Foundation

/// The items of one location in load order, with an identity index (VIEWS-G280, VIEWS-G281).
///
/// An immutable value: every change produces a new table, so arrangements computed off the main
/// actor keep working on the version they started with. The items are stored column by column in
/// a ``CompactItemTable`` (names in one arena, interned parent folders and types, fixed-width
/// columns, sparse side tables), so an item costs about 110 bytes instead of a ``FileItem`` (264
/// bytes stride before its heap storage). Per-tab projections refer to rows of a table by 4-byte
/// indices (``ContentsSnapshot``), so tabs that share a directory model add only their projection.
public nonisolated struct ItemTable: Sendable {
    /// The compact rows; ``CompactItemTable`` is a random-access collection of ``FileItem``
    /// whose subscript materializes one row.
    public let rows: CompactItemTable

    /// An empty table.
    public static let empty = ItemTable(rows: CompactItemTable())

    private init(rows: CompactItemTable) {
        self.rows = rows
    }

    /// A table of `items`; later duplicates of an identity replace earlier ones.
    public init(_ items: [FileItem]) {
        self.init(rows: CompactItemTable(items))
    }

    /// Every item in load order, materialized (O(n)): prefer ``subscript(_:)``, ``rows`` or the
    /// single-field accessors of ``rows`` for large tables.
    public var items: [FileItem] { Array(rows) }

    /// The item at a load-order index.
    public subscript(index: Int) -> FileItem { rows[index] }

    /// The number of items.
    public var count: Int { rows.count }
    /// Whether the table is empty.
    public var isEmpty: Bool { rows.isEmpty }

    /// The index of an item.
    public func index(of id: ItemID) -> Int? { rows.index(of: id) }

    /// The item with an identity.
    public func item(withID id: ItemID) -> FileItem? { rows.item(withID: id) }

    /// Whether an item is in the table.
    public func contains(_ id: ItemID) -> Bool { rows.contains(id) }

    /// The identity of the item at a load-order index (without materializing the item).
    public func id(at index: Int) -> ItemID { rows.id(at: index) }

    /// The identities in load order.
    public var ids: [ItemID] { rows.ids }

    /// A table with `batch` appended (items already present are replaced in place).
    public func appending(_ batch: [FileItem]) -> ItemTable {
        guard !batch.isEmpty else { return self }
        return ItemTable(rows: rows.appending(batch))
    }

    /// The result of applying a change set.
    public struct Change: Sendable {
        /// The new table.
        public var table: ItemTable
        /// The identities that were added.
        public var added: [ItemID]
        /// The identities that were updated.
        public var updated: [ItemID]
        /// The identities that were removed.
        public var removed: [ItemID]

        /// Whether anything changed.
        public var isEmpty: Bool { added.isEmpty && updated.isEmpty && removed.isEmpty }
    }

    /// Applies additions, updates and removals.
    public func applying(added: [FileItem], updated: [FileItem], removed: [ItemID]) -> Change {
        let removedSet = Set(removed.filter { rows.contains($0) })
        var result = rows
        if !removedSet.isEmpty { result.remove(ids: removedSet) }
        var addedIDs: [ItemID] = []
        var updatedIDs: [ItemID] = []
        for item in updated + added {
            if let existing = result.index(of: item.id) {
                if result[existing] != item {
                    result.replace(at: existing, with: item)
                    updatedIDs.append(item.id)
                }
            } else {
                result.upsert(item)
                addedIDs.append(item.id)
            }
        }
        return Change(table: ItemTable(rows: result), added: addedIDs, updated: updatedIDs, removed: Array(removedSet))
    }

    /// Replaces items by other items at their rows (renamed or moved items keep their load-order
    /// position, SRCH-027); an item of a new identity that is already in the table is removed
    /// from its old row. Pairs whose old identity is not in the table are skipped.
    public func replacing(_ replacements: [(old: ItemID, new: FileItem)]) -> Change {
        var result = rows
        var added: [ItemID] = []
        var updated: [ItemID] = []
        var removed: [ItemID] = []
        for (old, new) in replacements {
            guard let row = result.index(of: old) else { continue }
            if old == new.id {
                guard result[row] != new else { continue }
                result.replace(at: row, with: new)
                updated.append(old)
            } else {
                result.replace(at: row, with: new)
                removed.append(old)
                added.append(new.id)
            }
        }
        return Change(table: ItemTable(rows: result), added: added, updated: updated, removed: removed)
    }

    /// The difference to a complete new list (Refresh, rescans): the new table keeps the old
    /// load order for unchanged items.
    public func replacing(with newItems: [FileItem]) -> Change {
        // The last occurrence of an identity wins, like ``init(_:)``.
        var latest: [ItemID: Int] = [:]
        latest.reserveCapacity(newItems.count)
        for (index, item) in newItems.enumerated() { latest[item.id] = index }
        var removed: [ItemID] = []
        for row in rows.indices {
            let id = rows.id(at: row)
            if latest[id] == nil { removed.append(id) }
        }
        var added: [FileItem] = []
        var updated: [FileItem] = []
        var seen = Set<ItemID>()
        seen.reserveCapacity(latest.count)
        for item in newItems where seen.insert(item.id).inserted {
            guard let index = latest[item.id] else { continue }
            let incoming = newItems[index]
            if let old = rows.index(of: item.id) {
                if rows[old] != incoming { updated.append(incoming) }
            } else {
                added.append(incoming)
            }
        }
        return applying(added: added, updated: updated, removed: removed)
    }

    /// The memory the items use (the budget of VIEWS-G280/VIEWS-G281): every column, the name
    /// arena, the interned parents and types and the sparse side tables
    /// (``CompactItemTable/memoryFootprint``).
    public var estimatedBytes: Int { rows.memoryFootprint }

    /// ``estimatedBytes`` per item, `0` for an empty table.
    public var bytesPerItem: Double { rows.bytesPerItem }
}

/// The sparse side table of extended (T2/T3) values of one folder model (VIEWS-G280): only items
/// that have been visible, at most ``capacity`` entries, least recently used evicted first.
public nonisolated struct ExtendedValueCache: Sendable {
    /// The most items kept.
    public static let defaultCapacity = 5_000

    private var values: [ItemID: [PropertyKey: PropertyValue]] = [:]
    private var usage: [ItemID: UInt64] = [:]
    private var clock: UInt64 = 0
    /// The most items kept.
    public let capacity: Int

    /// An empty cache.
    public init(capacity: Int = ExtendedValueCache.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    /// The number of items with values.
    public var count: Int { values.count }

    /// The value of a property of an item, `nil` when not loaded.
    public func value(of id: ItemID, key: PropertyKey) -> PropertyValue? { values[id]?[key] }

    /// The loaded values of an item.
    public func values(of id: ItemID) -> [PropertyKey: PropertyValue] { values[id] ?? [:] }

    /// The keys already loaded for an item.
    public func loadedKeys(of id: ItemID) -> Set<PropertyKey> { values[id].map { Set($0.keys) } ?? [] }

    /// Stores values (marks the item as recently used) and evicts the least recently used items
    /// beyond the capacity.
    public mutating func store(_ newValues: [PropertyKey: PropertyValue], for id: ItemID) {
        clock += 1
        values[id, default: [:]].merge(newValues) { _, new in new }
        usage[id] = clock
        guard values.count > capacity else { return }
        let excess = values.count - capacity
        for (victim, _) in usage.sorted(by: { $0.value < $1.value }).prefix(excess) {
            values[victim] = nil
            usage[victim] = nil
        }
    }

    /// Marks an item as recently used.
    public mutating func touch(_ id: ItemID) {
        guard values[id] != nil else { return }
        clock += 1
        usage[id] = clock
    }

    /// Removes one property of items (the other values stay).
    public mutating func removeValues(of key: PropertyKey, for ids: some Sequence<ItemID>) {
        for id in ids {
            guard values[id]?[key] != nil else { continue }
            values[id]?[key] = nil
            if values[id]?.isEmpty == true {
                values[id] = nil
                usage[id] = nil
            }
        }
    }

    /// Removes the values of items.
    public mutating func remove(_ ids: some Sequence<ItemID>) {
        for id in ids {
            values[id] = nil
            usage[id] = nil
        }
    }

    /// Keeps only the values of `ids` (memory pressure: drop non-visible items, VIEWS-G284).
    public mutating func retainOnly(_ ids: Set<ItemID>) {
        for id in values.keys where !ids.contains(id) {
            values[id] = nil
            usage[id] = nil
        }
    }

    /// Removes everything.
    public mutating func removeAll() {
        values.removeAll()
        usage.removeAll()
    }

    /// A provider for sorting and grouping by loaded values (a snapshot of the cache).
    public var valueProvider: @Sendable (FileItem, PropertyKey) -> PropertyValue? {
        let snapshot = values
        return { item, key in snapshot[item.id]?[key] }
    }
}
