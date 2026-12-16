import Foundation
import UniformTypeIdentifiers

/// The compact item record of a folder model (VIEWS-G280): the T0 and T1 fields of many
/// ``FileItem``s stored column by column, at about 115 bytes per item including the name, instead
/// of a ``FileItem`` per row (264 bytes stride before its heap storage).
///
/// - Names live in one UTF-8 arena; the parent folder of each item is interned, so the path, the
///   URL and the ``ItemID`` of an ordinary listing item are derived from parent and name.
/// - Kind, flags, the interned (content type, type description) pair, sizes and the modified and
///   created dates are fixed-width columns; the accessed and added dates get their columns only
///   once an item carries them (they are T2 values, loaded when their columns are visible).
/// - Everything else (tags, cloud status, link target, archive path, localized display names,
///   identities or URLs that do not follow from parent and name, `extra` values) lives in sparse
///   side tables that hold only the items that have such a value. They are keyed by a record
///   number that a row keeps for its lifetime, so removing rows never re-keys them, and a layout
///   bit per row says whether a side table holds anything for it.
/// - Identities are found through an open-addressing index of 32-bit row numbers.
///
/// Changes cost what they touch (VIEW-204): an update, an addition or a rename is O(1); removing
/// k rows moves the fixed-width columns with `memmove`, drops the k side-table entries and
/// re-places the 32-bit index entries, without re-interning, re-hashing or copying any name. The
/// bytes of replaced and removed names stay in the arena until they outweigh the live names; the
/// arena is then rewritten once (amortized O(1) per byte).
///
/// The table is a value with copy-on-write columns and a `RandomAccessCollection` of
/// ``FileItem``: subscripting materializes the row as a ``FileItem`` equal to the item that was
/// stored. Accessors such as ``name(at:)`` and ``dateModified(at:)`` read single fields without
/// building the item, for sorting and grouping. Later duplicates of an identity replace the
/// earlier row in place.
public struct CompactItemTable: Sendable, RandomAccessCollection {
    public typealias Element = FileItem
    public typealias Index = Int

    // MARK: Columns

    /// UTF-8 bytes of every stored name (replaced and removed names leave their bytes until the
    /// arena is rewritten, see ``compactNameArenaIfWasteful()``).
    private var nameBytes: [UInt8] = []
    private var nameOffsets: [UInt32] = []
    private var nameLengths: [UInt32] = []
    private var parentIndices: [UInt32] = []
    private var kinds: [UInt8] = []
    /// ``Layout`` bits per row.
    private var layouts: [UInt8] = []
    private var flagBits: [UInt32] = []
    private var typeIndices: [UInt32] = []
    private var sizes: [Int64] = []
    private var allocatedSizes: [Int64] = []
    private var modifiedDates: [Double] = []
    private var createdDates: [Double] = []
    private var accessedDates: [Double]?
    private var addedDates: [Double]?
    private var idHashes: [UInt32] = []
    /// The record number of each row: the key of its side-table entries, fixed for the row's
    /// lifetime (rows move when earlier rows are removed, records do not).
    private var records: [UInt32] = []
    private var nextRecord: UInt32 = 0
    /// The bytes of the names the rows use (the rest of ``nameBytes`` is garbage).
    private var liveNameByteCount = 0

    // MARK: Interned values

    private var parents: [String] = []
    private var parentLookup: [String: UInt32] = [:]
    /// The parent interned last: listings store thousands of items of one folder in a row.
    private var lastParentIndex: UInt32?
    private var types: [TypeEntry] = []
    private var typeLookup: [TypeEntry: UInt32] = [:]

    // MARK: Sparse side tables (only records that have a value)

    private var idOverrides: [UInt32: ItemID] = [:]
    private var urlOverrides: [UInt32: URL] = [:]
    private var displayNameOverrides: [UInt32: String] = [:]
    private var tagValues: [UInt32: [FinderTag]] = [:]
    private var cloudStatuses: [UInt32: CloudItemStatus] = [:]
    private var linkTargets: [UInt32: URL] = [:]
    private var archivePaths: [UInt32: String] = [:]
    private var extras: [UInt32: [PropertyKey: PropertyValue]] = [:]

    // MARK: Identity index

    /// Open addressing with linear probing: row + 1, 0 = empty; the capacity is a power of two
    /// at least twice the row count.
    private var slots: [Int32] = []

    private struct TypeEntry: Hashable, Sendable {
        let contentType: UTType?
        let typeDescription: String
    }

    private struct Layout: OptionSet {
        let rawValue: UInt8
        /// The URL has a directory path (folders, packages, volumes).
        static let directoryURL = Layout(rawValue: 1 << 0)
        /// The display name is the display form of the name (``FileNameCodec/display(_:)``).
        static let derivedDisplayName = Layout(rawValue: 1 << 1)
        /// The identity does not follow from parent and name (``idOverrides``).
        static let idOverride = Layout(rawValue: 1 << 2)
        /// The URL does not follow from parent and name (``urlOverrides``).
        static let urlOverride = Layout(rawValue: 1 << 3)
        /// The display name is stored (``displayNameOverrides``).
        static let displayNameOverride = Layout(rawValue: 1 << 4)
        /// Tags, cloud status, link target, archive path or `extra` values are stored.
        static let extendedValues = Layout(rawValue: 1 << 5)
    }

    /// Sentinel of a missing size.
    private static let noSize = Int64.min

    /// The kinds by their stored index.
    private static let kindsByIndex = ItemKind.allCases

    /// Garbage name bytes tolerated before the arena is rewritten, at least.
    private static let minimumNameGarbage = 64 * 1_024

    // MARK: Creation

    /// An empty table.
    public init() {}

    /// A table of `items` in their order; later duplicates of an identity replace earlier ones.
    public init<S: Sequence>(_ items: S) where S.Element == FileItem {
        self.init()
        let expected = items.underestimatedCount
        if expected > 0 { reserveCapacity(expected) }
        for item in items { upsert(item) }
    }

    /// Reserves column storage for `count` rows.
    public mutating func reserveCapacity(_ count: Int) {
        nameOffsets.reserveCapacity(count)
        nameLengths.reserveCapacity(count)
        parentIndices.reserveCapacity(count)
        kinds.reserveCapacity(count)
        layouts.reserveCapacity(count)
        flagBits.reserveCapacity(count)
        typeIndices.reserveCapacity(count)
        sizes.reserveCapacity(count)
        allocatedSizes.reserveCapacity(count)
        modifiedDates.reserveCapacity(count)
        createdDates.reserveCapacity(count)
        idHashes.reserveCapacity(count)
        records.reserveCapacity(count)
        nameBytes.reserveCapacity(count * 24)
        if slots.count < count * 2 { rebuildIndex(capacity: Self.indexCapacity(for: count)) }
    }

    /// A table with `batch` appended; items already present are replaced in place.
    public func appending<S: Sequence>(_ batch: S) -> CompactItemTable where S.Element == FileItem {
        var copy = self
        for item in batch { copy.upsert(item) }
        return copy
    }

    /// Stores `item`: a new row at the end, or the row of an item with the same identity (O(1)).
    public mutating func upsert(_ item: FileItem) {
        if let row = index(of: item.id) {
            write(item, at: row, isNewRow: false)
        } else {
            let row = count
            appendEmptyRow()
            write(item, at: row, isNewRow: true)
            insertIntoIndex(row: row)
        }
        compactNameArenaIfWasteful()
    }

    /// Replaces the item at `row`; its identity may change (O(1)). An existing row of the new
    /// identity is removed. Returns `false` when `row` is out of range.
    @discardableResult
    public mutating func replace(at row: Int, with item: FileItem) -> Bool {
        guard indices.contains(row) else { return false }
        guard !rowHasIdentity(row, item.id) else {
            write(item, at: row, isNewRow: false)
            compactNameArenaIfWasteful()
            return true
        }
        // Look the new identity up while the index still describes the old rows.
        let other = index(of: item.id)
        removeFromIndex(row: row)
        write(item, at: row, isNewRow: false)
        place(row: row)
        if let other { remove(sortedRows: [other]) }
        compactNameArenaIfWasteful()
        return true
    }

    /// Removes the items with the given identities; the other rows keep their order.
    public mutating func remove(ids: Set<ItemID>) {
        var rows: [Int] = []
        rows.reserveCapacity(ids.count)
        for id in ids {
            if let row = index(of: id) { rows.append(row) }
        }
        guard !rows.isEmpty else { return }
        rows.sort()
        var unique: [Int] = []
        unique.reserveCapacity(rows.count)
        for row in rows where unique.last != row { unique.append(row) }
        remove(sortedRows: unique)
        compactNameArenaIfWasteful()
    }

    /// A copy without the garbage bytes of replaced names and with tight column capacities.
    public func compacted() -> CompactItemTable {
        CompactItemTable(rowsOf: self, keeping: Array(indices))
    }

    // MARK: Collection

    /// The number of items.
    public var count: Int { nameOffsets.count }
    public var startIndex: Int { 0 }
    public var endIndex: Int { count }
    public func index(after position: Int) -> Int { position + 1 }
    public func index(before position: Int) -> Int { position - 1 }

    /// The item at `position`, materialized from the columns.
    public subscript(position: Int) -> FileItem {
        let record = records[position]
        let layout = Layout(rawValue: layouts[position])
        let name = name(at: position)
        let joined = joinedPath(at: position)
        let url = (layout.contains(.urlOverride) ? urlOverrides[record] : nil)
            ?? URL(filePath: joined, directoryHint: layout.contains(.directoryURL) ? .isDirectory : .notDirectory)
        let id = (layout.contains(.idOverride) ? idOverrides[record] : nil) ?? ItemID(rawValue: joined)
        let displayName: String
        if layout.contains(.displayNameOverride), let stored = displayNameOverrides[record] {
            displayName = stored
        } else {
            displayName = layout.contains(.derivedDisplayName) ? FileNameCodec.display(name) : name
        }
        let type = types[Int(typeIndices[position])]
        let size = sizes[position]
        let allocated = allocatedSizes[position]
        let extended = layout.contains(.extendedValues)
        return FileItem(
            id: id,
            url: url,
            name: name,
            displayName: displayName,
            kind: Self.kindsByIndex[Int(kinds[position])],
            contentType: type.contentType,
            typeDescription: type.typeDescription,
            size: size == Self.noSize ? nil : size,
            allocatedSize: allocated == Self.noSize ? nil : allocated,
            dateCreated: Self.date(createdDates[position]),
            dateModified: Self.date(modifiedDates[position]),
            dateAccessed: accessedDates.flatMap { Self.date($0[position]) },
            dateAdded: addedDates.flatMap { Self.date($0[position]) },
            flags: ItemFlags(rawValue: flagBits[position]),
            tags: extended ? tagValues[record] ?? [] : [],
            cloudStatus: extended ? cloudStatuses[record] : nil,
            linkTarget: extended ? linkTargets[record] : nil,
            archivePath: extended ? archivePaths[record] : nil,
            extra: extended ? extras[record] ?? [:] : [:]
        )
    }

    // MARK: Lookups and single fields

    /// The row of an identity.
    public func index(of id: ItemID) -> Int? {
        guard !slots.isEmpty else { return nil }
        let hash = Self.hash(of: id.rawValue)
        let mask = slots.count - 1
        var slot = Int(hash) & mask
        while true {
            let stored = slots[slot]
            if stored == 0 { return nil }
            let row = Int(stored) - 1
            if idHashes[row] == hash, rowHasIdentity(row, id) { return row }
            slot = (slot + 1) & mask
        }
    }

    /// The item with an identity.
    public func item(withID id: ItemID) -> FileItem? { index(of: id).map { self[$0] } }

    /// Whether an item is in the table.
    public func contains(_ id: ItemID) -> Bool { index(of: id) != nil }

    /// The identities in row order.
    public var ids: [ItemID] { indices.map(id(at:)) }

    /// The identity of a row.
    public func id(at row: Int) -> ItemID {
        if Layout(rawValue: layouts[row]).contains(.idOverride), let stored = idOverrides[records[row]] { return stored }
        return ItemID(rawValue: joinedPath(at: row))
    }

    /// The on-disk name of a row.
    public func name(at row: Int) -> String {
        let start = Int(nameOffsets[row])
        let length = Int(nameLengths[row])
        return nameBytes.withUnsafeBufferPointer { buffer in
            String(decoding: UnsafeBufferPointer(rebasing: buffer[start..<(start + length)]), as: UTF8.self)
        }
    }

    /// The kind of a row.
    public func kind(at row: Int) -> ItemKind { Self.kindsByIndex[Int(kinds[row])] }
    /// The flags of a row.
    public func flags(at row: Int) -> ItemFlags { ItemFlags(rawValue: flagBits[row]) }
    /// The type description of a row.
    public func typeDescription(at row: Int) -> String { types[Int(typeIndices[row])].typeDescription }
    /// The logical size of a row.
    public func size(at row: Int) -> Int64? { sizes[row] == Self.noSize ? nil : sizes[row] }
    /// The modification date of a row.
    public func dateModified(at row: Int) -> Date? { Self.date(modifiedDates[row]) }
    /// The creation date of a row.
    public func dateCreated(at row: Int) -> Date? { Self.date(createdDates[row]) }

    // MARK: Memory metric

    /// The bytes the table holds on the heap: every column at its capacity, the name arena,
    /// the interned parents and types, and the sparse side tables (entries at the dictionary load
    /// factor plus the heap storage of their values). Swift collection headers count as 32 bytes.
    public var memoryFootprint: Int {
        func array<T>(_ values: [T]) -> Int { values.capacity * MemoryLayout<T>.stride + 32 }
        func dictionary<K, V>(_ values: [K: V], valueHeap: (V) -> Int = { _ in 0 }) -> Int {
            guard !values.isEmpty else { return 0 }
            let entries = values.capacity * (MemoryLayout<K>.stride + MemoryLayout<V>.stride) + values.capacity / 8 + 64
            return entries + values.values.reduce(0) { $0 + valueHeap($1) }
        }
        func stringHeap(_ string: String) -> Int { string.utf8.count > 15 ? string.utf8.count + 32 : 0 }
        func urlHeap(_ url: URL) -> Int { url.absoluteString.utf8.count + 96 }
        var total = array(nameBytes) + array(nameOffsets) + array(nameLengths) + array(parentIndices) + array(kinds) + array(layouts)
            + array(flagBits) + array(typeIndices) + array(sizes) + array(allocatedSizes) + array(modifiedDates) + array(createdDates)
            + array(idHashes) + array(records) + array(slots)
        if let accessedDates { total += array(accessedDates) }
        if let addedDates { total += array(addedDates) }
        total += array(parents) + parents.reduce(0) { $0 + stringHeap($1) } + dictionary(parentLookup)
        total += array(types) + types.reduce(0) { $0 + stringHeap($1.typeDescription) } + dictionary(typeLookup)
        total += dictionary(idOverrides) { stringHeap($0.rawValue) }
        total += dictionary(urlOverrides, valueHeap: urlHeap)
        total += dictionary(displayNameOverrides, valueHeap: stringHeap)
        total += dictionary(tagValues) { tags in 32 + tags.count * MemoryLayout<FinderTag>.stride + tags.reduce(0) { $0 + stringHeap($1.name) } }
        total += dictionary(cloudStatuses) { status in
            if case .error(let message) = status { return stringHeap(message) }
            return 0
        }
        total += dictionary(linkTargets, valueHeap: urlHeap)
        total += dictionary(archivePaths, valueHeap: stringHeap)
        total += dictionary(extras) { values in 64 + values.count * (MemoryLayout<PropertyKey>.stride + MemoryLayout<PropertyValue>.stride) * 2 }
        return total
    }

    /// ``memoryFootprint`` per item, `0` for an empty table.
    public var bytesPerItem: Double { isEmpty ? 0 : Double(memoryFootprint) / Double(count) }

    /// The bytes of the name arena, garbage of replaced and removed names included (the arena is
    /// rewritten once the garbage outweighs the live names).
    var nameArenaByteCount: Int { nameBytes.count }

    // MARK: Writing rows

    private mutating func appendEmptyRow() {
        nameOffsets.append(0)
        nameLengths.append(0)
        parentIndices.append(0)
        kinds.append(0)
        layouts.append(0)
        flagBits.append(0)
        typeIndices.append(0)
        sizes.append(Self.noSize)
        allocatedSizes.append(Self.noSize)
        modifiedDates.append(.nan)
        createdDates.append(.nan)
        accessedDates?.append(.nan)
        addedDates?.append(.nan)
        idHashes.append(0)
        records.append(nextRecord)
        nextRecord &+= 1
    }

    private mutating func write(_ item: FileItem, at position: Int, isNewRow: Bool) {
        let record = records[position]
        let old = Layout(rawValue: layouts[position])
        let name = item.name
        // Parent and name give the path; URL and identity are stored only when they differ.
        let directory = item.url.hasDirectoryPath
        let parentPath = Self.parentPath(of: item.url)
        let joined = Self.join(parent: parentPath, name: name)
        parentIndices[position] = intern(parent: parentPath)
        storeName(name, at: position, replacing: !isNewRow)
        var layout: Layout = directory ? [.directoryURL] : []

        let derivedURL = URL(filePath: joined, directoryHint: directory ? .isDirectory : .notDirectory)
        let storesURL = derivedURL != item.url
        if storesURL || old.contains(.urlOverride) { Self.set(&urlOverrides, record, storesURL ? item.url : nil) }
        if storesURL { layout.insert(.urlOverride) }

        // Byte equality: the identity index hashes and compares UTF-8 bytes.
        let storesID = !Self.sameBytes(item.id.rawValue, joined)
        if storesID || old.contains(.idOverride) { Self.set(&idOverrides, record, storesID ? item.id : nil) }
        if storesID { layout.insert(.idOverride) }

        let storedDisplayName: String?
        if item.displayName == FileNameCodec.display(name) {
            layout.insert(.derivedDisplayName)
            storedDisplayName = nil
        } else {
            storedDisplayName = item.displayName == name ? nil : item.displayName
        }
        if storedDisplayName != nil || old.contains(.displayNameOverride) { Self.set(&displayNameOverrides, record, storedDisplayName) }
        if storedDisplayName != nil { layout.insert(.displayNameOverride) }

        let hasExtended = !item.tags.isEmpty || item.cloudStatus != nil || item.linkTarget != nil || item.archivePath != nil || !item.extra.isEmpty
        if hasExtended || old.contains(.extendedValues) {
            Self.set(&tagValues, record, item.tags.isEmpty ? nil : item.tags)
            Self.set(&cloudStatuses, record, item.cloudStatus)
            Self.set(&linkTargets, record, item.linkTarget)
            Self.set(&archivePaths, record, item.archivePath)
            Self.set(&extras, record, item.extra.isEmpty ? nil : item.extra)
        }
        if hasExtended { layout.insert(.extendedValues) }

        layouts[position] = layout.rawValue
        kinds[position] = UInt8(Self.kindsByIndex.firstIndex(of: item.kind) ?? 0)
        flagBits[position] = item.flags.rawValue
        typeIndices[position] = intern(type: TypeEntry(contentType: item.contentType, typeDescription: item.typeDescription))
        sizes[position] = item.size ?? Self.noSize
        allocatedSizes[position] = item.allocatedSize ?? Self.noSize
        modifiedDates[position] = Self.seconds(item.dateModified)
        createdDates[position] = Self.seconds(item.dateCreated)
        if let accessed = item.dateAccessed {
            if accessedDates == nil { accessedDates = Array(repeating: .nan, count: count) }
            accessedDates?[position] = accessed.timeIntervalSinceReferenceDate
        } else {
            accessedDates?[position] = .nan
        }
        if let added = item.dateAdded {
            if addedDates == nil { addedDates = Array(repeating: .nan, count: count) }
            addedDates?[position] = added.timeIntervalSinceReferenceDate
        } else {
            addedDates?[position] = .nan
        }
        idHashes[position] = Self.hash(of: item.id.rawValue)
    }

    /// Sets or clears one side-table entry. Static on purpose: a non-mutating method called with
    /// `&self.table` makes Swift copy `self`, and the copy's reference to the table makes every
    /// write copy the whole dictionary.
    private static func set<V>(_ table: inout [UInt32: V], _ record: UInt32, _ value: V?) {
        if let value { table[record] = value } else if !table.isEmpty, table[record] != nil { table[record] = nil }
    }

    /// Stores the UTF-8 bytes of `name` for a row; an unchanged name keeps its bytes.
    private mutating func storeName(_ name: String, at position: Int, replacing: Bool) {
        var name = name
        name.withUTF8 { utf8 in
            let oldLength = Int(nameLengths[position])
            if replacing {
                let oldStart = Int(nameOffsets[position])
                let unchanged = oldLength == utf8.count && nameBytes.withUnsafeBufferPointer { arena in
                    guard let stored = arena.baseAddress, let incoming = utf8.baseAddress else { return utf8.isEmpty }
                    return memcmp(stored + oldStart, incoming, utf8.count) == 0
                }
                if unchanged { return }
                liveNameByteCount -= oldLength
            }
            nameOffsets[position] = UInt32(nameBytes.count)
            nameLengths[position] = UInt32(utf8.count)
            nameBytes.append(contentsOf: utf8)
            liveNameByteCount += utf8.count
        }
    }

    private mutating func intern(parent: String) -> UInt32 {
        if let last = lastParentIndex, parents[Int(last)] == parent { return last }
        let index: UInt32
        if let known = parentLookup[parent] {
            index = known
        } else {
            index = UInt32(parents.count)
            parents.append(parent)
            parentLookup[parent] = index
        }
        lastParentIndex = index
        return index
    }

    private mutating func intern(type: TypeEntry) -> UInt32 {
        if let index = typeLookup[type] { return index }
        let index = UInt32(types.count)
        types.append(type)
        typeLookup[type] = index
        return index
    }

    // MARK: Removing rows

    /// Removes rows (ascending, unique): the fixed-width columns are moved down with `memmove`,
    /// the side-table entries of the removed records dropped and the index re-placed. Names stay
    /// in the arena as garbage.
    private mutating func remove(sortedRows rows: [Int]) {
        guard !rows.isEmpty else { return }
        for row in rows {
            let record = records[row]
            let layout = Layout(rawValue: layouts[row])
            if layout.contains(.idOverride) { idOverrides[record] = nil }
            if layout.contains(.urlOverride) { urlOverrides[record] = nil }
            if layout.contains(.displayNameOverride) { displayNameOverrides[record] = nil }
            if layout.contains(.extendedValues) {
                tagValues[record] = nil
                cloudStatuses[record] = nil
                linkTargets[record] = nil
                archivePaths[record] = nil
                extras[record] = nil
            }
            liveNameByteCount -= Int(nameLengths[row])
        }
        Self.removeRows(rows, from: &nameOffsets)
        Self.removeRows(rows, from: &nameLengths)
        Self.removeRows(rows, from: &parentIndices)
        Self.removeRows(rows, from: &kinds)
        Self.removeRows(rows, from: &layouts)
        Self.removeRows(rows, from: &flagBits)
        Self.removeRows(rows, from: &typeIndices)
        Self.removeRows(rows, from: &sizes)
        Self.removeRows(rows, from: &allocatedSizes)
        Self.removeRows(rows, from: &modifiedDates)
        Self.removeRows(rows, from: &createdDates)
        if var dates = accessedDates {
            accessedDates = nil
            Self.removeRows(rows, from: &dates)
            accessedDates = dates
        }
        if var dates = addedDates {
            addedDates = nil
            Self.removeRows(rows, from: &dates)
            addedDates = dates
        }
        Self.removeRows(rows, from: &idHashes)
        Self.removeRows(rows, from: &records)
        rebuildIndex(capacity: slots.count)
    }

    /// Removes the elements at `rows` (ascending, unique) and moves the others down, keeping their
    /// order: one `memmove` per run of kept elements.
    private static func removeRows<T: BitwiseCopyable>(_ rows: [Int], from column: inout [T]) {
        let total = column.count
        let stride = MemoryLayout<T>.stride
        column.withUnsafeMutableBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            var target = rows[0]
            var index = 0
            while index < rows.count {
                let next = index + 1 < rows.count ? rows[index + 1] : total
                let run = next - rows[index] - 1
                if run > 0 {
                    (base + target * stride).copyMemory(from: base + (rows[index] + 1) * stride, byteCount: run * stride)
                    target += run
                }
                index += 1
            }
        }
        column.removeLast(rows.count)
    }

    /// Rewrites the name arena in row order once the garbage of replaced and removed names
    /// outweighs the live names (and at least ``minimumNameGarbage`` bytes).
    private mutating func compactNameArenaIfWasteful() {
        let garbage = nameBytes.count - liveNameByteCount
        guard garbage > Swift.max(liveNameByteCount, Self.minimumNameGarbage) else { return }
        var arena: [UInt8] = []
        arena.reserveCapacity(liveNameByteCount)
        let rows = count
        nameBytes.withUnsafeBufferPointer { old in
            nameOffsets.withUnsafeMutableBufferPointer { offsets in
                nameLengths.withUnsafeBufferPointer { lengths in
                    var row = 0
                    while row < rows {
                        let start = Int(offsets[row])
                        let length = Int(lengths[row])
                        offsets[row] = UInt32(arena.count)
                        arena.append(contentsOf: UnsafeBufferPointer(rebasing: old[start..<(start + length)]))
                        row += 1
                    }
                }
            }
        }
        nameBytes = arena
        liveNameByteCount = arena.count
    }

    /// A table of the given rows of `source`, copied column by column.
    private init(rowsOf source: CompactItemTable, keeping rows: [Int]) {
        self.init()
        reserveCapacity(rows.count)
        for row in rows {
            let position = count
            appendEmptyRow()
            copyRow(row, of: source, to: position)
            insertIntoIndex(row: position)
        }
    }

    private mutating func copyRow(_ row: Int, of source: CompactItemTable, to position: Int) {
        let old = source.records[row]
        let new = records[position]
        let start = Int(source.nameOffsets[row])
        let length = Int(source.nameLengths[row])
        nameOffsets[position] = UInt32(nameBytes.count)
        nameLengths[position] = UInt32(length)
        nameBytes.append(contentsOf: source.nameBytes[start..<(start + length)])
        liveNameByteCount += length
        parentIndices[position] = intern(parent: source.parents[Int(source.parentIndices[row])])
        kinds[position] = source.kinds[row]
        let layout = Layout(rawValue: source.layouts[row])
        layouts[position] = layout.rawValue
        flagBits[position] = source.flagBits[row]
        typeIndices[position] = intern(type: source.types[Int(source.typeIndices[row])])
        sizes[position] = source.sizes[row]
        allocatedSizes[position] = source.allocatedSizes[row]
        modifiedDates[position] = source.modifiedDates[row]
        createdDates[position] = source.createdDates[row]
        if let dates = source.accessedDates, !dates[row].isNaN {
            if accessedDates == nil { accessedDates = Array(repeating: .nan, count: count) }
            accessedDates?[position] = dates[row]
        }
        if let dates = source.addedDates, !dates[row].isNaN {
            if addedDates == nil { addedDates = Array(repeating: .nan, count: count) }
            addedDates?[position] = dates[row]
        }
        idHashes[position] = source.idHashes[row]
        if layout.contains(.idOverride) { idOverrides[new] = source.idOverrides[old] }
        if layout.contains(.urlOverride) { urlOverrides[new] = source.urlOverrides[old] }
        if layout.contains(.displayNameOverride) { displayNameOverrides[new] = source.displayNameOverrides[old] }
        if layout.contains(.extendedValues) {
            if let value = source.tagValues[old] { tagValues[new] = value }
            if let value = source.cloudStatuses[old] { cloudStatuses[new] = value }
            if let value = source.linkTargets[old] { linkTargets[new] = value }
            if let value = source.archivePaths[old] { archivePaths[new] = value }
            if let value = source.extras[old] { extras[new] = value }
        }
    }

    // MARK: Identity index

    /// The smallest power of two (at least 16) that is at least twice `rows`.
    private static func indexCapacity(for rows: Int) -> Int {
        var capacity = 16
        while capacity < rows * 2 { capacity *= 2 }
        return capacity
    }

    /// Re-places every row in an index of `capacity` slots (at least the minimum for the rows).
    private mutating func rebuildIndex(capacity requested: Int) {
        let capacity = Swift.max(requested, Self.indexCapacity(for: count))
        if slots.count == capacity {
            slots.withUnsafeMutableBytes { bytes in
                if let base = bytes.baseAddress { memset(base, 0, bytes.count) }
            }
        } else {
            slots = [Int32](unsafeUninitializedCapacity: capacity) { buffer, initialized in
                if let base = buffer.baseAddress { memset(base, 0, capacity * MemoryLayout<Int32>.stride) }
                initialized = capacity
            }
        }
        let rows = count
        let mask = capacity - 1
        slots.withUnsafeMutableBufferPointer { slotBuffer in
            idHashes.withUnsafeBufferPointer { hashes in
                guard let slotBase = slotBuffer.baseAddress, let hashBase = hashes.baseAddress else { return }
                var row = 0
                while row < rows {
                    var slot = Int(hashBase[row]) & mask
                    while slotBase[slot] != 0 { slot = (slot + 1) & mask }
                    slotBase[slot] = Int32(row + 1)
                    row += 1
                }
            }
        }
    }

    /// Adds the last appended row to the index (growing it re-places every row).
    private mutating func insertIntoIndex(row: Int) {
        if slots.count < count * 2 { rebuildIndex(capacity: Self.indexCapacity(for: count)) } else { place(row: row) }
    }

    private mutating func place(row: Int) {
        let mask = slots.count - 1
        var slot = Int(idHashes[row]) & mask
        while slots[slot] != 0 { slot = (slot + 1) & mask }
        slots[slot] = Int32(row + 1)
    }

    /// Removes the slot of `row` (found through its stored hash) with backward-shift deletion, so
    /// every other identity stays reachable without tombstones.
    private mutating func removeFromIndex(row: Int) {
        guard !slots.isEmpty else { return }
        let mask = slots.count - 1
        let target = Int32(row + 1)
        var hole = Int(idHashes[row]) & mask
        while slots[hole] != target {
            if slots[hole] == 0 { return }
            hole = (hole + 1) & mask
        }
        var next = (hole + 1) & mask
        while slots[next] != 0 {
            let home = Int(idHashes[Int(slots[next]) - 1]) & mask
            // The entry may fill the hole when the hole lies on its probe path (home … next).
            if (next - home) & mask >= (next - hole) & mask {
                slots[hole] = slots[next]
                hole = next
            }
            next = (next + 1) & mask
        }
        slots[hole] = 0
    }

    // MARK: Helpers

    /// Whether `row` has the identity `id` (compared as UTF-8 bytes, without building a string).
    private func rowHasIdentity(_ row: Int, _ id: ItemID) -> Bool {
        if Layout(rawValue: layouts[row]).contains(.idOverride) {
            guard let stored = idOverrides[records[row]] else { return false }
            return Self.sameBytes(stored.rawValue, id.rawValue)
        }
        var parent = parents[Int(parentIndices[row])]
        var wanted = id.rawValue
        let start = Int(nameOffsets[row])
        let length = Int(nameLengths[row])
        return parent.withUTF8 { prefix in
            wanted.withUTF8 { bytes in
                let prefixCount = Self.isRoot(prefix) ? 0 : prefix.count
                guard bytes.count == prefixCount + 1 + length, let wantedBase = bytes.baseAddress else { return false }
                if prefixCount > 0 {
                    guard let prefixBase = prefix.baseAddress, memcmp(wantedBase, prefixBase, prefixCount) == 0 else { return false }
                }
                guard wantedBase[prefixCount] == UInt8(ascii: "/") else { return false }
                guard length > 0 else { return true }
                return nameBytes.withUnsafeBufferPointer { arena in
                    guard let arenaBase = arena.baseAddress else { return false }
                    return memcmp(wantedBase + prefixCount + 1, arenaBase + start, length) == 0
                }
            }
        }
    }

    /// The path of a row from its parent and name, built with one allocation.
    private func joinedPath(at row: Int) -> String {
        var parent = parents[Int(parentIndices[row])]
        let start = Int(nameOffsets[row])
        let length = Int(nameLengths[row])
        return parent.withUTF8 { prefix in
            nameBytes.withUnsafeBufferPointer { arena in
                let prefixCount = Self.isRoot(prefix) ? 0 : prefix.count
                let total = prefixCount + 1 + length
                return String(unsafeUninitializedCapacity: total) { buffer in
                    guard let base = buffer.baseAddress else { return 0 }
                    if prefixCount > 0, let source = prefix.baseAddress { base.initialize(from: source, count: prefixCount) }
                    base[prefixCount] = UInt8(ascii: "/")
                    if length > 0, let source = arena.baseAddress { (base + prefixCount + 1).initialize(from: source + start, count: length) }
                    return total
                }
            }
        }
    }

    /// Whether the UTF-8 bytes of a parent are "/" (its children's paths do not repeat the slash).
    private static func isRoot(_ prefix: UnsafeBufferPointer<UInt8>) -> Bool {
        prefix.count == 1 && prefix[0] == UInt8(ascii: "/")
    }

    /// The parent path of a URL without a trailing slash ("/" for items at the root): the path up
    /// to its last component, sliced from the path string.
    static func parentPath(of url: URL) -> String {
        let path = url.path(percentEncoded: false)
        let utf8 = path.utf8
        var end = utf8.endIndex
        // A directory path ends with "/"; the root stays "/".
        while end > utf8.startIndex, utf8[utf8.index(before: end)] == UInt8(ascii: "/") { end = utf8.index(before: end) }
        guard let slash = utf8[utf8.startIndex..<end].lastIndex(of: UInt8(ascii: "/")) else { return "/" }
        var parentEnd = slash
        while parentEnd > utf8.startIndex, utf8[utf8.index(before: parentEnd)] == UInt8(ascii: "/") { parentEnd = utf8.index(before: parentEnd) }
        guard parentEnd > utf8.startIndex else { return "/" }
        return String(path[path.startIndex..<parentEnd])
    }

    private static func join(parent: String, name: String) -> String {
        parent == "/" ? "/" + name : parent + "/" + name
    }

    /// Whether two strings have the same UTF-8 bytes (`==` compares canonical equivalence).
    private static func sameBytes(_ lhs: String, _ rhs: String) -> Bool {
        var lhs = lhs
        var rhs = rhs
        return lhs.withUTF8 { left in
            rhs.withUTF8 { right in
                guard left.count == right.count else { return false }
                guard let leftBase = left.baseAddress, let rightBase = right.baseAddress else { return left.isEmpty }
                return memcmp(leftBase, rightBase, left.count) == 0
            }
        }
    }

    private static func hash(of id: String) -> UInt32 {
        // FNV-1a over the UTF-8 bytes: stable within the process and cheap for paths.
        var id = id
        return id.withUTF8 { bytes in
            var hash: UInt32 = 2_166_136_261
            guard let base = bytes.baseAddress else { return hash }
            var index = 0
            while index < bytes.count {
                hash ^= UInt32(base[index])
                hash = hash &* 16_777_619
                index += 1
            }
            return hash
        }
    }

    private static func seconds(_ date: Date?) -> Double { date?.timeIntervalSinceReferenceDate ?? .nan }

    private static func date(_ seconds: Double) -> Date? {
        seconds.isNaN ? nil : Date(timeIntervalSinceReferenceDate: seconds)
    }
}
