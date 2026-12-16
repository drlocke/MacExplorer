import Foundation

// Comparison rules of Appendix C §C.4.9 for property values.

public extension PropertyValue {
    /// Whether the value counts as missing for sorting, grouping and filtering: `.none`, empty
    /// strings and lists, and an unrated rating (C.3.4).
    var isMissing: Bool {
        switch self {
        case .none: true
        case .string(let text): text.isEmpty
        case .strings(let list): list.isEmpty
        case .rating(let stars): stars <= 0
        default: false
        }
    }

    /// Compares two values of a property in ascending order (C.4.9 rule 2 and 3).
    ///
    /// Missing values are greater than every present value, so they sort last when ascending
    /// and first when the result is reversed for a descending sort (VIEW-046). Values of
    /// different kinds (which a single property never produces) order by kind.
    static func compare(
        _ lhs: PropertyValue,
        _ rhs: PropertyValue,
        valueType: PropertyValueType? = nil,
        collation: NaturalCompare = NaturalCompare()
    ) -> ComparisonResult {
        switch (lhs.isMissing, rhs.isMissing) {
        case (true, true): return .orderedSame
        case (true, false): return .orderedDescending
        case (false, true): return .orderedAscending
        case (false, false): break
        }
        switch (lhs, rhs) {
        case let (.string(a), .string(b)):
            return compareStrings(a, b, valueType: valueType, collation: collation)
        case let (.strings(a), .strings(b)):
            return compareLists(a, b, valueType: valueType, collation: collation)
        case let (.integer(a), .integer(b)):
            return order(a, b)
        case let (.number(a), .number(b)):
            return order(a, b)
        case let (.integer(a), .number(b)):
            return order(Double(a), b)
        case let (.number(a), .integer(b)):
            return order(a, Double(b))
        case let (.size(a), .size(b)):
            return order(a, b)
        case let (.date(a), .date(b)):
            return order(a, b)
        case let (.duration(a), .duration(b)):
            return order(a, b)
        case let (.rating(a), .rating(b)):
            return order(a, b)
        case let (.bool(a), .bool(b)):
            return a == b ? .orderedSame : (a ? .orderedDescending : .orderedAscending)
        case let (.dimensions(aw, ah), .dimensions(bw, bh)):
            let areaOrder = order(Int64(aw) * Int64(ah), Int64(bw) * Int64(bh))
            return areaOrder != .orderedSame ? areaOrder : order(aw, bw)
        default:
            return order(lhs.kindRank, rhs.kindRank)
        }
    }

    /// Strings compare naturally; enumerations in declared order; versions numerically;
    /// paths component by component.
    private static func compareStrings(
        _ a: String, _ b: String, valueType: PropertyValueType?, collation: NaturalCompare
    ) -> ComparisonResult {
        switch valueType {
        case .enumeration(let id):
            let enumeration = PropertyEnumeration.enumeration(id)
            let ia = enumeration.index(of: a) ?? Int.max, ib = enumeration.index(of: b) ?? Int.max
            if ia != ib { return order(ia, ib) }
            return collation.compare(a, b)
        case .version:
            if a == b { return .orderedSame }
            return a.compare(b, options: [.numeric, .caseInsensitive, .forcedOrdering], range: nil, locale: collation.locale)
        case .path:
            return comparePaths(a, b, collation: collation)
        default:
            return collation.compare(a, b)
        }
    }

    /// Lists: each list sorted naturally, then compared element by element (shorter first).
    private static func compareLists(
        _ a: [String], _ b: [String], valueType: PropertyValueType?, collation: NaturalCompare
    ) -> ComparisonResult {
        let elementType: PropertyValueType? = {
            if case .enumeration = valueType { return valueType }
            return nil
        }()
        let sortedA = a.sorted { compareStrings($0, $1, valueType: elementType, collation: collation) == .orderedAscending }
        let sortedB = b.sorted { compareStrings($0, $1, valueType: elementType, collation: collation) == .orderedAscending }
        for (x, y) in zip(sortedA, sortedB) {
            let result = compareStrings(x, y, valueType: elementType, collation: collation)
            if result != .orderedSame { return result }
        }
        return order(sortedA.count, sortedB.count)
    }

    /// Paths compare component by component with the natural order.
    static func comparePaths(_ a: String, _ b: String, collation: NaturalCompare) -> ComparisonResult {
        if a == b { return .orderedSame }
        let componentsA = a.split(separator: "/", omittingEmptySubsequences: true)
        let componentsB = b.split(separator: "/", omittingEmptySubsequences: true)
        for (x, y) in zip(componentsA, componentsB) {
            let result = collation.compare(String(x), String(y))
            if result != .orderedSame { return result }
        }
        let countOrder = order(componentsA.count, componentsB.count)
        return countOrder != .orderedSame ? countOrder : collation.compare(a, b)
    }

    private var kindRank: Int {
        switch self {
        case .string: 0
        case .strings: 1
        case .integer: 2
        case .number: 3
        case .size: 4
        case .date: 5
        case .duration: 6
        case .rating: 7
        case .bool: 8
        case .dimensions: 9
        case .none: 10
        }
    }

    private static func order<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : (b < a ? .orderedDescending : .orderedSame)
    }
}
