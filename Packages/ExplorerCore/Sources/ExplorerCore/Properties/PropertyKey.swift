import Foundation

/// The identity of a property: a column in the Details view, a sort/group/filter key, a row in
/// the details pane or the Properties ▸ Details tab, and an AQS property name.
///
/// Raw values are the keys of Appendix C (camelCase, for example `"dateModified"`). The
/// well-known keys are generated into `PropertyKey+Catalog.swift` from Appendix C; the
/// descriptions (titles, value types, widths, sources, buckets) live in `PropertyCatalog`.
public struct PropertyKey: RawRepresentable, Hashable, Codable, Sendable, CustomStringConvertible {
    /// The key name (`dateModified`), stored in view settings and filters.
    public var rawValue: String
    /// A key from its name.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// A key from its name (`PropertyKey("dateModified")`).
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }
}

public extension PropertyKey {
    /// The legacy Finder label number (1–7) of a file that has a label but no user tags
    /// (`_kMDItemFinderLabel`, SEARCH-G013), carried in ``FileItem/extra`` as an integer by tag
    /// scans. It is not a catalog property: no column, sort or AQS keyword addresses it.
    static let legacyFinderLabel = PropertyKey("_kMDItemFinderLabel")
}

extension PropertyKey: Comparable {
    public static func < (lhs: PropertyKey, rhs: PropertyKey) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// A property value in a form that can be sorted, grouped, filtered and formatted.
public enum PropertyValue: Hashable, Codable, Sendable {
    /// Text.
    case string(String)
    /// Several texts (authors, tags, keywords).
    case strings([String])
    /// An integer.
    case integer(Int64)
    /// A floating-point number.
    case number(Double)
    /// A size in bytes.
    case size(Int64)
    /// A date.
    case date(Date)
    /// A duration in seconds.
    case duration(TimeInterval)
    /// Star rating 0…5 (0 = unrated).
    case rating(Int)
    /// A Boolean.
    case bool(Bool)
    /// Pixel dimensions.
    case dimensions(width: Int, height: Int)
    /// A value that is known to be absent (sorts after every present value).
    case none

    /// Whether the value is `.none`.
    public var isNone: Bool {
        if case .none = self { return true }
        return false
    }
}

/// How a property is sorted within a view: the key and the direction.
public struct SortDescriptor: Hashable, Codable, Sendable {
    /// The sorted property.
    public var key: PropertyKey
    /// Whether the order is ascending.
    public var ascending: Bool

    /// A sort descriptor, ascending by default.
    public init(key: PropertyKey, ascending: Bool = true) {
        self.key = key
        self.ascending = ascending
    }

    /// The same key in the other direction (clicking the sorted column header again).
    public var reversed: SortDescriptor { SortDescriptor(key: key, ascending: !ascending) }
}

/// The eight Windows File Explorer layouts (Ctrl+Shift+1…8).
public enum ViewLayout: String, Codable, Sendable, CaseIterable {
    /// Extra large icons (256 pt).
    case extraLargeIcons
    /// Large icons (96 pt).
    case largeIcons
    /// Medium icons (48 pt).
    case mediumIcons
    /// Small icons (16 pt).
    case smallIcons
    /// List (column-major small icons).
    case list
    /// Details (columns).
    case details
    /// Tiles.
    case tiles
    /// Content.
    case content

    /// Whether the layout is one of the four icon sizes (continuous zoom applies).
    public var isIconLayout: Bool {
        switch self {
        case .extraLargeIcons, .largeIcons, .mediumIcons, .smallIcons: true
        case .list, .details, .tiles, .content: false
        }
    }
}
