import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The check boxes of a column filter (VIEW-060, VIEW-062): the buckets present in the
/// **unfiltered** items (the hidden-items rule applies, no column or kind filter), sorted like
/// ascending groups (dates oldest first), with counts. Extended (T2/T3) properties are read for
/// every item first (VIEWS-G272). The arrangement is the Model's (``ContentsArranger``); the
/// buckets are Core's (``ColumnFilter``).
@MainActor
enum ColumnFilterOptions {
    /// Folders up to this size are computed synchronously (menus).
    static let synchronousLimit = 5_000

    /// The inputs of a computation, captured on the main actor.
    struct Inputs: Sendable {
        var table: ItemTable
        var settings: ArrangementSettings
        var arrangement: ContentsArranger.Context
        var grouping: ItemGrouper.Context
    }

    /// The inputs for a tab.
    static func inputs(for tab: TabModel) -> Inputs {
        let table = tab.directory?.table ?? .empty
        var settings = tab.contents.settings
        settings.columnFilters = []
        settings.kindFilter = []
        settings.groupBy = nil
        var arrangement = tab.app.arrangementContext()
        let valueProvider = tab.directory?.extendedValues.valueProvider
        arrangement.valueProvider = valueProvider
        let grouping = ItemGrouper.Context(
            now: arrangement.now, calendar: arrangement.calendar, locale: arrangement.locale, sizeUnits: settings.sizeUnits,
            usesNaturalOrder: settings.usesNaturalOrder, nameFormatter: DisplayNameFormatter(showsExtensions: settings.showsFileNameExtensions),
            valueContext: PropertyValueContext(homeDirectory: arrangement.homeDirectory), valueProvider: valueProvider, tagSpelling: arrangement.tagSpelling
        )
        return Inputs(table: table, settings: settings, arrangement: arrangement, grouping: grouping)
    }

    /// The options computed from inputs (pure; runs anywhere).
    nonisolated static func options(for key: PropertyKey, inputs: Inputs) -> [ColumnFilter.Option] {
        let snapshot = ContentsArranger.arrange(inputs.table, settings: inputs.settings, context: inputs.arrangement, generation: 0)
        var seen = Set<ItemID>()
        let items = snapshot.items.filter { seen.insert($0.id).inserted }
        return ColumnFilter(context: inputs.grouping).options(for: key, in: items)
    }

    /// Whether the options of `key` can be computed synchronously (eager property, small folder).
    static func isImmediate(_ key: PropertyKey, tab: TabModel) -> Bool {
        let tier = PropertyCatalog.descriptor(for: key)?.tier ?? .t0
        return (tier == .t0 || tier == .t1) && (tab.directory?.table.count ?? 0) <= synchronousLimit
    }

    /// The options now (menus); `nil` when they must be computed in the background.
    static func immediateOptions(for key: PropertyKey, tab: TabModel) -> [ColumnFilter.Option]? {
        guard isImmediate(key, tab: tab) else { return nil }
        return options(for: key, inputs: inputs(for: tab))
    }

    /// The options after reading the property for every item (popover).
    static func loadOptions(for key: PropertyKey, tab: TabModel) async -> [ColumnFilter.Option]? {
        guard await tab.metadata.prepareArrangement(by: key) else { return nil }
        let inputs = inputs(for: tab)
        return await Task.detached(priority: .userInitiated) { options(for: key, inputs: inputs) }.value
    }

    /// Toggles one bucket of a column's filter (OR within the column, AND across columns).
    static func toggle(_ bucketID: String, of key: PropertyKey, in tab: TabModel) {
        var filters = tab.columnFilters
        if let index = filters.firstIndex(where: { $0.key == key }) {
            if filters[index].selectedBuckets.contains(bucketID) { filters[index].selectedBuckets.remove(bucketID) } else { filters[index].selectedBuckets.insert(bucketID) }
        } else {
            filters.append(ColumnFilterSelection(key: key, selectedBuckets: [bucketID]))
        }
        tab.columnFilters = filters
    }

    /// Replaces the calendar ranges of a date column's filter (VIEW-062).
    static func setDateRange(_ range: ClosedRange<Date>?, of key: PropertyKey, in tab: TabModel, calendar: Calendar) {
        var filters = tab.columnFilters
        var selection = filters.first(where: { $0.key == key }) ?? ColumnFilterSelection(key: key)
        selection.selectedBuckets = selection.selectedBuckets.filter { ColumnFilter.dateRange(fromBucketID: $0, calendar: calendar) == nil }
        if let range { selection.selectedBuckets.insert(ColumnFilter.dateRangeBucketID(from: range.lowerBound, to: range.upperBound, calendar: calendar)) }
        filters.removeAll { $0.key == key }
        filters.append(selection)
        tab.columnFilters = filters
    }

    /// The checked buckets of a column.
    static func selectedBuckets(of key: PropertyKey, in tab: TabModel) -> Set<String> {
        tab.columnFilters.first(where: { $0.key == key })?.selectedBuckets ?? []
    }
}
