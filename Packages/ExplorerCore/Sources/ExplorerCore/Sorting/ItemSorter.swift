import Foundation

/// Sorts items like Windows File Explorer (VIEW-040…VIEW-047, Appendix C §C.4.9).
///
/// The comparator chain is: folders block → sort keys (primary, then up to two secondary keys)
/// → natural name ascending → path → original position. The block rule follows
/// `view.keepFoldersOnTop` (D-01): on, folders stay above files in both directions; off, the
/// exact Windows order (folders first when ascending, **last** when descending). Missing values
/// sort after present values when ascending and before them when descending. The result is
/// deterministic and stable.
///
/// Values are extracted once per item; every sort key is turned into a dense rank (strings with
/// precomputed ``NaturalCompare/SortKey``s), and the final order is an integer sort over the
/// packed ranks, so 100,000 items sort well within the §4.9 budget off the main actor.
public struct ItemSorter: Sendable {
    /// The sort settings of a view (ViewSettings.sort and the global sorting settings).
    public struct Options: Sendable {
        /// The sort keys, primary first (1–3 levels; more are ignored).
        public var sort: [SortDescriptor]
        /// `view.keepFoldersOnTop`.
        public var keepsFoldersOnTop: Bool
        /// `view.naturalSort`.
        public var usesNaturalOrder: Bool
        /// The collation locale.
        public var locale: Locale
        /// Whether the full path breaks ties (search results, where names repeat).
        public var breaksTiesByPath: Bool
        /// The names used for `name` (extension hiding, VIEW-108).
        public var nameFormatter: DisplayNameFormatter
        /// Context for computed values (`~` abbreviations).
        public var valueContext: PropertyValueContext
        /// Supplies values for properties that are not in the item (for example from a metadata
        /// cache); `nil` results fall back to ``FileItem/propertyValue(for:context:)``.
        public var valueProvider: (@Sendable (FileItem, PropertyKey) -> PropertyValue?)?

        /// Options; the default sorts by name in natural order with folders on top (D-01).
        public init(
            sort: [SortDescriptor] = [SortDescriptor(key: .name)],
            keepsFoldersOnTop: Bool = true,
            usesNaturalOrder: Bool = true,
            locale: Locale = .autoupdatingCurrent,
            breaksTiesByPath: Bool = true,
            nameFormatter: DisplayNameFormatter = DisplayNameFormatter(),
            valueContext: PropertyValueContext = PropertyValueContext(),
            valueProvider: (@Sendable (FileItem, PropertyKey) -> PropertyValue?)? = nil
        ) {
            self.sort = sort
            self.keepsFoldersOnTop = keepsFoldersOnTop
            self.usesNaturalOrder = usesNaturalOrder
            self.locale = locale
            self.breaksTiesByPath = breaksTiesByPath
            self.nameFormatter = nameFormatter
            self.valueContext = valueContext
            self.valueProvider = valueProvider
        }
    }

    /// The settings in effect.
    public var options: Options

    /// A sorter.
    public init(options: Options = Options()) {
        self.options = options
    }

    /// The items in sorted order.
    public func sorted(_ items: [FileItem]) -> [FileItem] {
        sortedIndices(of: items).map { items[$0] }
    }

    /// The indices of `items` in sorted order.
    public func sortedIndices(of items: [FileItem]) -> [Int] {
        guard items.count > 1 else { return Array(items.indices) }
        let collation = NaturalCompare(numeric: options.usesNaturalOrder, locale: options.locale)
        let descriptors = Array(options.sort.prefix(3))
        let count = items.count
        let bits = max(1, Int.bitWidth - (count - 1).leadingZeroBitCount)
        let pathItems = options.breaksTiesByPath ? items : nil
        // Every name is needed only when the name is a sort key (or the ranks do not fit the
        // packed words). Otherwise names only order the items that tie on every key, which
        // spares the natural-order keys of 100,000 names on a re-sort by date or size (VIEWS-G286).
        let nameRanks: [Int]? = bits > 20 || descriptors.contains(where: { $0.key == .name })
            ? Self.nameRanks(names: nameKeys(of: items, at: nil, collation: collation), items: pathItems, collation: collation)
            : nil
        let columnRanks: [[Int]] = descriptors.map { descriptor in
            if descriptor.key == .name, let nameRanks { return nameRanks }
            return self.columnRanks(of: items, key: descriptor.key, collation: collation)
        }
        // Measured sizes (DEV-206) compare folders with files: the largest item is on top.
        let isMeasured = descriptors.first.map { Self.measuredKeys.contains($0.key) } ?? false
        let isFolder = isMeasured ? [Bool](repeating: false, count: count) : items.map(\.sortsAsFolder)
        let primaryAscending = descriptors.first?.ascending ?? true
        let foldersFirst = options.keepsFoldersOnTop || primaryAscending
        // Pack block + up to three column ranks into one word and the name rank + position into
        // another when they fit; otherwise compare element by element.
        if bits <= 20 {
            var high = [UInt64](repeating: 0, count: count)
            for index in 0..<count {
                var word: UInt64 = (isFolder[index] == foldersFirst) ? 0 : 1
                for (column, descriptor) in zip(columnRanks, descriptors) {
                    let rank = UInt64(column[index])
                    let ordered = descriptor.ascending ? rank : UInt64(count) &- rank
                    word = (word << 21) | ordered
                }
                word <<= UInt64(21 * (3 - columnRanks.count))
                high[index] = word
            }
            guard let nameRanks else {
                let order = Array(0..<count).sorted { lhs, rhs in high[lhs] != high[rhs] ? high[lhs] < high[rhs] : lhs < rhs }
                return orderingTiesByName(order, high: high, items: items, collation: collation)
            }
            var low = [UInt64](repeating: 0, count: count)
            for index in 0..<count { low[index] = (UInt64(nameRanks[index]) << 21) | UInt64(index) }
            return Array(0..<count).sorted { lhs, rhs in
                high[lhs] != high[rhs] ? high[lhs] < high[rhs] : low[lhs] < low[rhs]
            }
        }
        let names = nameRanks ?? []
        return Array(0..<count).sorted { lhs, rhs in
            if isFolder[lhs] != isFolder[rhs] { return isFolder[lhs] == foldersFirst }
            for (column, descriptor) in zip(columnRanks, descriptors) where column[lhs] != column[rhs] {
                return descriptor.ascending ? column[lhs] < column[rhs] : column[lhs] > column[rhs]
            }
            if names[lhs] != names[rhs] { return names[lhs] < names[rhs] }
            return lhs < rhs
        }
    }

    /// Whether `lhs` sorts before `rhs` (for incremental inserts).
    public func areInIncreasingOrder(_ lhs: FileItem, _ rhs: FileItem) -> Bool {
        sortedIndices(of: [rhs, lhs]) == [1, 0]
    }

    /// The index at which `item` would be inserted into `sortedItems` (already in this order).
    public func insertionIndex(of item: FileItem, in sortedItems: [FileItem]) -> Int {
        var low = 0, high = sortedItems.count
        while low < high {
            let middle = (low + high) / 2
            if areInIncreasingOrder(sortedItems[middle], item) { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

// MARK: - Large inputs (VIEWS-G286)

extension ItemSorter {
    /// The item count above which per-item values are computed in chunks on all cores.
    static let parallelThreshold = 20_000

    /// The columns of the disk space analysis (DEV-206).
    static let measuredKeys: Set<PropertyKey> = [.storageSize, .storageShare]

    /// The natural-order keys of the display names of `items` (of the items at `indices`
    /// only, in their order, when given).
    func nameKeys(of items: [FileItem], at indices: [Int]?, collation: NaturalCompare) -> [NaturalCompare.SortKey] {
        let formatter = options.nameFormatter
        if let indices {
            return Self.parallelMap(count: indices.count) { collation.sortKey(for: formatter.displayName(for: items[indices[$0]])) }
        }
        return Self.parallelMap(count: items.count) { collation.sortKey(for: formatter.displayName(for: items[$0])) }
    }

    /// Dense ascending ranks of one column; missing values get the highest rank. Numeric
    /// columns (dates, sizes, durations) rank plain numbers; other values are compared once
    /// per distinct value, because kinds, types and authors repeat across a folder.
    func columnRanks(of items: [FileItem], key: PropertyKey, collation: NaturalCompare) -> [Int] {
        let provider = options.valueProvider
        let context = options.valueContext
        var values = Self.parallelMap(count: items.count) { provider?(items[$0], key) ?? items[$0].propertyValue(for: key, context: context) }
        // A folder that is not measured yet is the smallest, not the largest.
        if Self.measuredKeys.contains(key) { values = values.map { $0.isMissing ? .number(-1) : $0 } }
        if let ranks = Self.numericRanks(of: values) { return ranks }
        var slots: [PropertyValue: Int] = [:]
        var distinct: [PropertyValue] = []
        var slotOfItem = [Int](repeating: 0, count: values.count)
        for (index, value) in values.enumerated() {
            if let slot = slots[value] {
                slotOfItem[index] = slot
            } else {
                slots[value] = distinct.count
                slotOfItem[index] = distinct.count
                distinct.append(value)
            }
        }
        let valueType = PropertyCatalog.descriptor(for: key)?.valueType
        let distinctRanks = Self.ranks(of: distinct.map { Self.sortValue($0, valueType: valueType, collation: collation) }, collation: collation)
        return slotOfItem.map { distinctRanks[$0] }
    }

    /// Dense ranks of a column whose present values are all numbers (`nil` otherwise), in the
    /// order of ``compare(_:_:collation:)``: missing values last, equal numbers share a rank.
    static func numericRanks(of values: [PropertyValue]) -> [Int]? {
        var numbers = [Double](repeating: 0, count: values.count)
        var isMissing = [Bool](repeating: false, count: values.count)
        for (index, value) in values.enumerated() {
            if value.isMissing {
                isMissing[index] = true
                continue
            }
            let number: Double
            switch value {
            case .integer(let integer): number = Double(integer)
            case .number(let double): number = double
            case .size(let bytes): number = Double(bytes)
            case .date(let date): number = date.timeIntervalSinceReferenceDate
            case .duration(let seconds): number = seconds
            case .rating(let stars): number = Double(stars)
            default: return nil
            }
            guard !number.isNaN else { return nil }
            numbers[index] = number
        }
        let order = values.indices.filter { !isMissing[$0] }.sorted { numbers[$0] < numbers[$1] }
        var ranks = [Int](repeating: 0, count: values.count)
        var rank = 0
        for (position, index) in order.enumerated() {
            if position > 0, numbers[order[position - 1]] != numbers[index] { rank += 1 }
            ranks[index] = rank
        }
        let missingRank = order.isEmpty ? 0 : rank + 1
        for index in values.indices where isMissing[index] { ranks[index] = missingRank }
        return ranks
    }

    /// `order` (sorted by `high`, ties by index) with every run of equal `high` words ordered
    /// by name, path and index: the names of only the tied items are needed.
    func orderingTiesByName(_ order: [Int], high: [UInt64], items: [FileItem], collation: NaturalCompare) -> [Int] {
        var tieRuns: [Range<Int>] = []
        var start = 0
        while start < order.count {
            var end = start + 1
            while end < order.count, high[order[end]] == high[order[start]] { end += 1 }
            if end - start > 1 { tieRuns.append(start..<end) }
            start = end
        }
        let runs = tieRuns
        guard !runs.isEmpty else { return order }
        let pathItems = options.breaksTiesByPath ? items : nil
        let tiedCount = runs.reduce(0) { $0 + $1.count }
        var result = order
        result.withUnsafeMutableBufferPointer { buffer in
            let destination = UncheckedBuffer(base: buffer.baseAddress)
            let orderRun: @Sendable (Range<Int>) -> Void = { run in
                guard let base = destination.base else { return }
                let indices = Array(order[run])
                let keys = nameKeys(of: items, at: indices, collation: collation)
                let named = Self.nameOrder(keys: keys, itemIndices: indices, items: pathItems, collation: collation)
                for (offset, position) in named.positions.enumerated() { base[run.lowerBound + offset] = indices[position] }
            }
            if tiedCount > Self.parallelThreshold, runs.count > 1 {
                DispatchQueue.concurrentPerform(iterations: runs.count) { orderRun(runs[$0]) }
            } else {
                runs.forEach(orderRun)
            }
        }
        return result
    }

    /// `transform` of every index in `0..<count`, in chunks on all cores for large counts.
    static func parallelMap<T>(count: Int, _ transform: @Sendable (Int) -> T) -> [T] {
        guard count > parallelThreshold else { return (0..<count).map(transform) }
        let chunkSize = 4_096
        let chunks = (count + chunkSize - 1) / chunkSize
        return [T](unsafeUninitializedCapacity: count) { buffer, initializedCount in
            let destination = UncheckedBuffer(base: buffer.baseAddress)
            DispatchQueue.concurrentPerform(iterations: chunks) { chunk in
                guard let base = destination.base else { return }
                let start = chunk * chunkSize
                for index in start..<min(count, start + chunkSize) { (base + index).initialize(to: transform(index)) }
            }
            initializedCount = count
        }
    }
}

/// A destination written by parallel chunks.
struct UncheckedBuffer<Element>: @unchecked Sendable {
    // @unchecked: every chunk writes only its own disjoint range, and the buffer outlives the
    // `concurrentPerform` call that writes it.
    let base: UnsafeMutablePointer<Element>?
}

// MARK: - Ranks

extension ItemSorter {
    /// A comparable representation of one property value.
    enum SortValue {
        case missing
        case number(Double)
        case text(NaturalCompare.SortKey)
        case texts([NaturalCompare.SortKey])
        case ordinal(Int, NaturalCompare.SortKey)
        case ordinals([Int])
        case version(String)
        case path([NaturalCompare.SortKey], String)
        case bool(Bool)
        case dimensions(area: Int64, width: Int)
    }

    static func sortValue(_ value: PropertyValue, valueType: PropertyValueType?, collation: NaturalCompare) -> SortValue {
        if value.isMissing { return .missing }
        switch value {
        case .none: return .missing
        case .string(let text):
            switch valueType {
            case .enumeration(let id):
                return .ordinal(PropertyEnumeration.enumeration(id).index(of: text) ?? Int.max, collation.sortKey(for: text))
            case .version:
                return .version(text)
            case .path:
                return .path(text.split(separator: "/").map { collation.sortKey(for: String($0)) }, text)
            default:
                return .text(collation.sortKey(for: text))
            }
        case .strings(let list):
            if case .enumeration(let id) = valueType {
                let enumeration = PropertyEnumeration.enumeration(id)
                return .ordinals(list.map { enumeration.index(of: $0) ?? Int.max }.sorted())
            }
            return .texts(collation.sorted(list).map(collation.sortKey(for:)))
        case .integer(let number): return .number(Double(number))
        case .number(let number): return .number(number)
        case .size(let bytes): return .number(Double(bytes))
        case .date(let date): return .number(date.timeIntervalSinceReferenceDate)
        case .duration(let seconds): return .number(seconds)
        case .rating(let stars): return .number(Double(stars))
        case .bool(let flag): return .bool(flag)
        case .dimensions(let width, let height): return .dimensions(area: Int64(width) * Int64(height), width: width)
        }
    }

    /// Dense ascending ranks of the names, ties broken by path (search results). Paths are
    /// computed only for items whose names tie, once per item.
    static func nameRanks(names: [NaturalCompare.SortKey], items: [FileItem]?, collation: NaturalCompare) -> [Int] {
        let order = nameOrder(keys: names, itemIndices: nil, items: items, collation: collation)
        var ranks = [Int](repeating: 0, count: names.count)
        var rank = 0
        for (position, index) in order.positions.enumerated() {
            if position > 0 {
                let previous = order.positions[position - 1]
                let sameName = names[previous].primary == names[index].primary && names[previous].string == names[index].string
                if !sameName || order.paths[previous] != order.paths[index] { rank += 1 }
            }
            ranks[index] = rank
        }
        return ranks
    }

    /// Positions in name order, with the paths of the items whose names tie.
    struct NameOrder {
        /// Positions into the keys, in ascending name order.
        var positions: [Int]
        /// The standardized path per position, computed only for items whose names tie when
        /// ties are broken by path.
        var paths: [String?]
    }

    /// Orders `keys` by name, then by path when `items` are given (search results, where names
    /// repeat), then by position. `itemIndices[p]` is the item of position `p` (ascending;
    /// `nil` = the position itself).
    static func nameOrder(keys: [NaturalCompare.SortKey], itemIndices: [Int]?, items: [FileItem]?, collation: NaturalCompare) -> NameOrder {
        let count = keys.count
        func sameName(_ lhs: Int, _ rhs: Int) -> Bool { keys[lhs].primary == keys[rhs].primary && keys[lhs].string == keys[rhs].string }
        var positions = Array(0..<count).sorted { lhs, rhs in
            let a = keys[lhs], b = keys[rhs]
            if a.primary != b.primary { return a.primary < b.primary }
            let result = collation.tieBreak(a.string, b.string)
            return result == .orderedSame ? lhs < rhs : result == .orderedAscending
        }
        var paths = [String?](repeating: nil, count: count)
        guard let items else { return NameOrder(positions: positions, paths: paths) }
        var tieRuns: [Range<Int>] = []
        var start = 0
        while start < count {
            var end = start + 1
            while end < count, sameName(positions[start], positions[end]) { end += 1 }
            if end - start > 1 { tieRuns.append(start..<end) }
            start = end
        }
        guard !tieRuns.isEmpty else { return NameOrder(positions: positions, paths: paths) }
        // The path and its components' keys of each tied item, computed once (comparePaths
        // would compute the keys again for every comparison).
        let tied = tieRuns.flatMap { positions[$0] }
        let resolved = parallelMap(count: tied.count) { offset -> (String, [NaturalCompare.SortKey]) in
            let path = items[itemIndices?[tied[offset]] ?? tied[offset]].url.standardizedFileURL.path
            return (path, path.split(separator: "/", omittingEmptySubsequences: true).map { collation.sortKey(for: String($0)) })
        }
        var componentKeys = [[NaturalCompare.SortKey]](repeating: [], count: count)
        for (offset, position) in tied.enumerated() {
            paths[position] = resolved[offset].0
            componentKeys[position] = resolved[offset].1
        }
        for run in tieRuns {
            positions[run].sort { lhs, rhs in
                let pathA = paths[lhs] ?? "", pathB = paths[rhs] ?? ""
                if pathA != pathB {
                    return comparePaths(pathA, componentKeys[lhs], pathB, componentKeys[rhs], collation: collation) == .orderedAscending
                }
                return lhs < rhs
            }
        }
        return NameOrder(positions: positions, paths: paths)
    }

    /// ``PropertyValue/comparePaths(_:_:collation:)`` with the components' keys precomputed.
    static func comparePaths(_ a: String, _ componentsA: [NaturalCompare.SortKey], _ b: String, _ componentsB: [NaturalCompare.SortKey],
                             collation: NaturalCompare) -> ComparisonResult {
        if a == b { return .orderedSame }
        for (x, y) in zip(componentsA, componentsB) {
            let result = collation.compare(x, y)
            if result != .orderedSame { return result }
        }
        let countOrder = order(componentsA.count, componentsB.count)
        return countOrder != .orderedSame ? countOrder : collation.compare(a, b)
    }

    /// Dense ascending ranks of one column; missing values get the highest rank.
    static func ranks(of values: [SortValue], collation: NaturalCompare) -> [Int] {
        let order = Array(values.indices).sorted { lhs, rhs in
            let result = compare(values[lhs], values[rhs], collation: collation)
            return result == .orderedSame ? lhs < rhs : result == .orderedAscending
        }
        var ranks = [Int](repeating: 0, count: values.count)
        var rank = 0
        for (position, index) in order.enumerated() {
            if position > 0, compare(values[order[position - 1]], values[index], collation: collation) != .orderedSame { rank += 1 }
            ranks[index] = rank
        }
        return ranks
    }

    static func compare(_ lhs: SortValue, _ rhs: SortValue, collation: NaturalCompare) -> ComparisonResult {
        switch (lhs, rhs) {
        case (.missing, .missing): return .orderedSame
        case (.missing, _): return .orderedDescending
        case (_, .missing): return .orderedAscending
        case let (.number(x), .number(y)): return order(x, y)
        case let (.text(x), .text(y)): return collation.compare(x, y)
        case let (.texts(x), .texts(y)):
            for (p, q) in zip(x, y) {
                let result = collation.compare(p, q)
                if result != .orderedSame { return result }
            }
            return order(x.count, y.count)
        case let (.ordinal(x, xText), .ordinal(y, yText)):
            return x != y ? order(x, y) : collation.compare(xText, yText)
        case let (.ordinals(x), .ordinals(y)):
            for (p, q) in zip(x, y) where p != q { return order(p, q) }
            return order(x.count, y.count)
        case let (.version(x), .version(y)):
            if x == y { return .orderedSame }
            let result = x.compare(y, options: [.numeric, .caseInsensitive], range: nil, locale: collation.locale)
            return result == .orderedSame ? collation.compare(x, y) : result
        case let (.path(x, xText), .path(y, yText)):
            for (p, q) in zip(x, y) {
                let result = collation.compare(p, q)
                if result != .orderedSame { return result }
            }
            let countOrder = order(x.count, y.count)
            return countOrder != .orderedSame ? countOrder : collation.compare(xText, yText)
        case let (.bool(x), .bool(y)): return x == y ? .orderedSame : (x ? .orderedDescending : .orderedAscending)
        case let (.dimensions(xArea, xWidth), .dimensions(yArea, yWidth)):
            return xArea != yArea ? order(xArea, yArea) : order(xWidth, yWidth)
        default:
            return order(rank(of: lhs), rank(of: rhs))
        }
    }

    private static func rank(of value: SortValue) -> Int {
        switch value {
        case .missing: 99
        case .number: 0
        case .text: 1
        case .texts: 2
        case .ordinal: 3
        case .ordinals: 4
        case .version: 5
        case .path: 6
        case .bool: 7
        case .dimensions: 8
        }
    }

    private static func order<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : (b < a ? .orderedDescending : .orderedSame)
    }
}
