import Foundation

/// A filter of the folder comparison (CMP-004).
public enum ComparisonFilter: String, Hashable, Sendable, CaseIterable {
    /// Different on both sides, whichever is newer.
    case different
    /// Different, the left item is newer.
    case leftNewer
    /// Different, the right item is newer.
    case rightNewer
    /// Only on the left side.
    case onlyLeft
    /// Only on the right side.
    case onlyRight
    /// The same on both sides.
    case same
    /// A side could not be read.
    case unreadable

    /// The states the filter shows.
    public var states: Set<ComparisonState> {
        switch self {
        case .different: [.different, .leftNewer, .rightNewer]
        case .leftNewer: [.leftNewer]
        case .rightNewer: [.rightNewer]
        case .onlyLeft: [.onlyLeft]
        case .onlyRight: [.onlyRight]
        case .same: [.same]
        case .unreadable: [.unreadable]
        }
    }

    /// The states shown by a set of filters; no filter shows everything.
    public static func states(of filters: Set<ComparisonFilter>) -> Set<ComparisonState> {
        filters.isEmpty ? Set(ComparisonState.allCases) : filters.reduce(into: []) { $0.formUnion($1.states) }
    }
}
