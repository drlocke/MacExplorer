import Foundation

/// Column-header filters and the command bar's Filter ▾ (VIEW-060…VIEW-065, D-14,
/// Appendix C §C.3.7).
///
/// The options of a column are the buckets present in the **unfiltered** items, sorted like
/// ascending groups (dates oldest first), with counts. Several values of one column combine with
/// OR, filters of several columns with AND; *Unspecified* matches missing values; a multi-valued
/// item matches when any of its values is checked. Date filters also accept calendar ranges
/// (``dateRangeBucketID(from:to:calendar:)``), OR-combined with the checked buckets.
public struct ColumnFilter: Sendable {
    /// One check box of a filter popover.
    public struct Option: Sendable, Hashable, Identifiable {
        /// The bucket the check box stands for (its identifier goes into `ColumnFilterSelection`).
        public let bucket: GroupBucket
        /// The number of unfiltered items in the bucket.
        public let count: Int
        /// "Text Document (12)".
        public let title: String

        public var id: String { bucket.id }
    }

    /// Time, calendar, locale and injected lookups (shared with Group By).
    public var context: ItemGrouper.Context

    /// A column filter.
    public init(context: ItemGrouper.Context = ItemGrouper.Context()) {
        self.context = context
    }

    /// The filter options of `key` for the unfiltered `items`.
    public func options(for key: PropertyKey, in items: [FileItem], bucketKind: BucketKind? = nil) -> [Option] {
        let grouper = ItemGrouper(key: key, ascending: true, bucketKind: bucketKind, context: context)
        return grouper.groups(for: items).map { group in
            Option(bucket: group.bucket, count: group.count, title: group.bucket.title(count: group.count, locale: context.locale))
        }
    }

    /// Whether `item` passes one column's selection (an inactive selection passes everything).
    public func matches(_ item: FileItem, selection: ColumnFilterSelection) -> Bool {
        guard selection.isActive else { return true }
        return Matcher(selection: selection, context: context).matches(item)
    }

    /// Whether `item` passes every selection (AND across columns).
    public func matches(_ item: FileItem, selections: [ColumnFilterSelection]) -> Bool {
        let matchers = selections.filter(\.isActive).map { Matcher(selection: $0, context: context) }
        return matchers.allSatisfy { $0.matches(item) }
    }

    /// The indices of the items that pass every selection, in input order.
    public func matchingIndices(of items: [FileItem], selections: [ColumnFilterSelection]) -> [Int] {
        let matchers = selections.filter(\.isActive).map { Matcher(selection: $0, context: context) }
        guard !matchers.isEmpty else { return Array(items.indices) }
        return items.indices.filter { index in matchers.allSatisfy { $0.matches(items[index]) } }
    }

    /// The items that pass every selection, in input order.
    public func apply(_ selections: [ColumnFilterSelection], to items: [FileItem]) -> [FileItem] {
        matchingIndices(of: items, selections: selections).map { items[$0] }
    }

    /// One column's selection with its bucket function computed once.
    struct Matcher {
        let selection: ColumnFilterSelection
        let calculator: ItemGrouper.BucketCalculator
        let ranges: [Range<Date>]
        let context: ItemGrouper.Context

        init(selection: ColumnFilterSelection, context: ItemGrouper.Context) {
            self.selection = selection
            self.context = context
            let kind = PropertyCatalog.descriptor(for: selection.key)?.bucketKind ?? .distinct
            calculator = ItemGrouper.BucketCalculator(key: selection.key, kind: kind, context: context)
            ranges = selection.selectedBuckets.compactMap { ColumnFilter.dateRange(fromBucketID: $0, calendar: context.calendar) }
        }

        func matches(_ item: FileItem) -> Bool {
            if calculator.buckets(for: item).contains(where: { selection.selectedBuckets.contains($0.bucket.id) }) { return true }
            guard !ranges.isEmpty, case .date(let date) = context.value(of: item, key: selection.key) else { return false }
            return ranges.contains { $0.contains(date) }
        }
    }

    // MARK: - Calendar ranges (VIEW-062)

    /// The bucket identifier of a calendar selection from the first to the last day (inclusive):
    /// `date.range:2026-09-01/2026-09-05`.
    public static func dateRangeBucketID(from start: Date, to end: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let (first, last) = start <= end ? (start, end) : (end, start)
        return "date.range:\(dayString(first, calendar: calendar))/\(dayString(last, calendar: calendar))"
    }

    /// The half-open interval of a calendar range identifier, `nil` for other identifiers.
    public static func dateRange(fromBucketID id: String, calendar: Calendar = .autoupdatingCurrent) -> Range<Date>? {
        guard id.hasPrefix("date.range:") else { return nil }
        let parts = id.dropFirst("date.range:".count).split(separator: "/")
        guard parts.count == 2, let start = day(from: String(parts[0]), calendar: calendar),
              let last = day(from: String(parts[1]), calendar: calendar),
              let end = calendar.date(byAdding: .day, value: 1, to: last), start < end else { return nil }
        return start..<end
    }

    // MARK: - Command bar Filter ▾ (D-14)

    /// The selection of the command bar's kind filter: primary kinds (C.3.6).
    public static func kindSelection(_ kinds: Set<KindMap.Kind>) -> ColumnFilterSelection {
        ColumnFilterSelection(key: .kind, selectedBuckets: Set(kinds.map { "kind.\($0.rawValue)" }))
    }

    // MARK: - Helpers

    private static func dayString(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0, month = components.month ?? 0, day = components.day ?? 0
        func pad(_ value: Int, _ width: Int) -> String {
            let text = String(value)
            return String(repeating: "0", count: max(0, width - text.count)) + text
        }
        return "\(pad(year, 4))-\(pad(month, 2))-\(pad(day, 2))"
    }

    private static func day(from text: String, calendar: Calendar) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
